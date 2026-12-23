# Ravers iOS

SwiftUI app backed by Supabase. Enter an email, receive a six-digit OTP by email,
and verify the code to open Home. Follow [the Supabase OTP setup guide](docs/EMAIL_OTP_SETUP.md).

## Rave Bunny's voice

After cloning, run `BunnySpeech/fetch-onnxruntime.sh` once. It fetches Microsoft's ONNX Runtime, which is too big for git; the app does not build without it. The voice file itself is downloaded by the app over Wi-Fi.
