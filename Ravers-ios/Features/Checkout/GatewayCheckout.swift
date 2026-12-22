import Foundation
import Supabase

/// Card / UPI payments for store orders and party passes through the shared `wallet` Edge Function
/// (the same server flow as Android, docs in Ravers-android/supabase/functions/wallet/handler.ts):
///
///   POST /checkout/orders/{id}/pay   or   /checkout/tickets/{id}/pay   {phone?}
///        -> {gateway_order_id, gateway, amount, checkout: {type, payment_session_id, order_id, environment}}
///        or {status: "pending", gateway_order_id}  (already paid at Cashfree, not credited yet)
///   POST /checkout/{gateway_order_id}/confirm  -> {status: paid | pending | failed, code?}
///
/// The server opens the gateway order with its own price, and only a Cashfree-side status or a signed
/// webhook marks anything paid. The SDK finishing is never taken as proof of payment.
@MainActor
enum GatewayCheckout {
    enum Outcome: Equatable {
        case paid, pending, failed(String)
        /// The server needs a mobile number: ask for it and pay again with it.
        case phoneRequired
    }

    struct Checkout: Decodable {
        let type: String
        let payment_session_id: String?
        let order_id: String?
        let environment: String?
    }
    struct PayResponse: Decodable {
        let status: String?
        let gateway_order_id: String
        let checkout: Checkout?
    }
    struct ConfirmResponse: Decodable { let status: String; let code: String? }
    private struct ErrorBody: Decodable { let code: String?; let message: String? }

    enum PaymentError: LocalizedError {
        case message(String)
        /// The server said no, with its code.
        case declined(code: String?, message: String)
        case alreadyPaid
        var errorDescription: String? {
            switch self {
            case .message(let m): m
            case .declined(_, let m): m
            case .alreadyPaid: "This is already paid."
            }
        }
    }

    /// Pays an order the user just placed (status pending). Returns once the server knows the result.
    static func payOrder(_ orderID: String, phone: String? = nil) async throws -> Outcome {
        try await pay(path: "/checkout/orders/\(orderID.lowercased())/pay", phone: phone)
    }

    /// Pays a pass the user just booked (status pending).
    static func payTicket(_ ticketID: String, phone: String? = nil) async throws -> Outcome {
        try await pay(path: "/checkout/tickets/\(ticketID.lowercased())/pay", phone: phone)
    }

    /// Loads Rave Tokens through Cashfree (`POST /wallet/topups {amount, phone?}`).
    static func payTopup(amount: Int, phone: String? = nil) async throws -> Outcome {
        var body: [String: Any] = ["amount": amount]
        if let phone { body["phone"] = phone }
        return try await pay(path: "/wallet/topups", body: body, topup: true)
    }

    /// Checks every payment opened on this phone whose result was lost (app closed mid-payment, callback
    /// missed), like Android. True when one was settled, so the caller should reload.
    @discardableResult
    static func confirmPending() async -> Bool {
        await PendingPayments.shared.confirmAll(confirm)
    }

    private static func pay(path: String, phone: String?) async throws -> Outcome {
        try await pay(path: path, body: phone.map { ["phone": $0] } ?? [:])
    }

    private static func pay(path: String, body: [String: Any], topup: Bool = false) async throws -> Outcome {
        try await run(phoneSent: body["phone"] != nil, topup: topup, pending: .shared,
                      start: { try await call("POST", path, body: body) }, openCheckout: open, confirm: confirm)
    }

    /// One payment: start, the payment screen, then always the server's answer, whatever the screen said
    /// (Android runGatewayPayment). The order id is saved before the screen opens. A token load keeps
    /// blocking a second one while the user may have paid; after a cancel or a failed screen it doesn't.
    static func run(phoneSent: Bool, topup: Bool, pending: PendingPayments, pollEvery: Duration = .seconds(2),
                    start: () async throws -> PayResponse, openCheckout: (Checkout) async throws -> Void,
                    confirm: (String) async -> PendingPayments.Answer) async throws -> Outcome {
        let started: PayResponse
        do {
            started = try await start()
        } catch PaymentError.alreadyPaid {
            return .paid
        } catch PaymentError.declined(code: "PHONE_REQUIRED", _) where !phoneSent {
            return .phoneRequired
        }
        let id = started.gateway_order_id
        pending.remember(id, topup: topup)

        if started.status != "pending", let checkout = started.checkout {
            do {
                try await openCheckout(checkout)
            } catch {
                // Cancelled or failed on screen, but money may still have moved (UPI app): ask the server.
                let outcome = pending.settle(id, await confirm(id))
                guard outcome == .pending else { return outcome }
                pending.unblock(id)
                if case CashfreeCheckout.CheckoutError.cancelled = error { return .pending }
                throw error
            }
        }

        // UPI can take a few seconds to settle.
        var answer = await confirm(id)
        var outcome = pending.settle(id, answer)
        var attempt = 0
        while outcome == .pending && answer != .unreachable && attempt < 5 {
            attempt += 1
            try await Task.sleep(for: pollEvery)
            answer = await confirm(id)
            outcome = pending.settle(id, answer)
        }
        return outcome
    }

    private static func open(_ c: Checkout) async throws {
        switch c.type {
        case "dummy":
            // Simulated payments are never allowed in a release build.
            #if !DEBUG
            throw PaymentError.message("Payments are temporarily unavailable. You have not been charged.")
            #endif
        case "cashfree":
            guard let session = c.payment_session_id, !session.isEmpty, let orderID = c.order_id,
                  let env = c.environment?.uppercased(), env == "SANDBOX" || env == "PRODUCTION" else {
                throw PaymentError.message("Payment checkout is unavailable. You have not been charged.")
            }
            guard CashfreeCheckout.shared.isAvailable else { throw CashfreeCheckout.CheckoutError.sdkUnavailable }
            try await CashfreeCheckout.shared.pay(orderID: orderID, paymentSessionID: session, sandbox: env == "SANDBOX")
        default:
            throw PaymentError.message("Unsupported payment type. You have not been charged.")
        }
    }

    private static func confirm(_ gid: String) async -> PendingPayments.Answer {
        do {
            let r: ConfirmResponse = try await call("POST", "/checkout/\(gid)/confirm", body: [:])
            return .status(r.status, code: r.code)
        } catch PaymentError.alreadyPaid {
            return .status("paid", code: nil)
        } catch PaymentError.declined(let code, _) {
            return .declined(code)
        } catch {
            return .unreachable
        }
    }

    private static func call<T: Decodable>(_ method: String, _ path: String, body: [String: Any]) async throws -> T {
        let client = try SupabaseManager.shared.makeClient()
        let session = try await client.auth.session
        guard AuthService.isVerifiedEmailUser(session.user),
              let root = URL(string: Bundle.main.infoDictionary?["SUPABASE_URL"] as? String ?? ""),
              root.scheme == "https" else {
            throw PaymentError.message("Sign in again to pay.")
        }
        var request = URLRequest(url: URL(string: root.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                                          + "/functions/v1/wallet" + path)!)
        request.httpMethod = method
        request.timeoutInterval = 25
        request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(Bundle.main.infoDictionary?["SUPABASE_ANON_KEY"] as? String ?? "", forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await PinnedSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw PaymentError.message("Couldn't connect to the payment service.")
        }
        guard (200..<300).contains(http.statusCode) else {
            let err = try? JSONDecoder().decode(ErrorBody.self, from: data)
            switch err?.code {
            case "ORDER_ALREADY_PAID": throw PaymentError.alreadyPaid
            case "PRICE_MISMATCH": throw PaymentError.message("The price changed. Go back and try again. You have not been charged.")
            case "SOLD_OUT": throw PaymentError.message("This pass just sold out. You have not been charged.")
            default:
                throw PaymentError.declined(code: err?.code, message: WalletMessages.forCode(
                    err?.code, err?.message ?? "Payment could not be started.") + " You have not been charged.")
            }
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

