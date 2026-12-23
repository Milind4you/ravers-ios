#!/bin/zsh
# Fetches Microsoft's own iPhone build of ONNX Runtime (MIT) into this folder. It is too big for git.
# Run once after cloning:  ios/BunnySpeech/fetch-onnxruntime.sh   (or pass a package you already downloaded)
set -e
VERSION=1.32.0
SHA=a9150bc2992cbbb6722070da9910e1ffa989a8bfc67bdd5bb8e745ca755641db
HERE=${0:A:h}; TMP=$(mktemp -d); trap 'rm -rf $TMP' EXIT
PACKAGE=${1:-$TMP/package.zip}
[[ -n $1 ]] || curl -fL -o $PACKAGE https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/$VERSION/microsoft.ml.onnxruntime.$VERSION.nupkg
[[ $(shasum -a 256 $PACKAGE | cut -d' ' -f1) == $SHA ]] || { echo "Not the expected package"; exit 1 }
unzip -qo $PACKAGE 'runtimes/ios/native/onnxruntime.xcframework.zip' LICENSE -d $TMP
unzip -qo $TMP/runtimes/ios/native/onnxruntime.xcframework.zip -d $TMP
F=onnxruntime.framework/onnxruntime
mkdir -p $TMP/headers; cp $TMP/onnxruntime.xcframework/ios-arm64/onnxruntime.framework/Headers/*.h $TMP/headers
for s in ios-arm64 ios-arm64_x86_64-simulator; do mkdir -p $TMP/$s; lipo $TMP/onnxruntime.xcframework/$s/$F -thin arm64 -output $TMP/$s/libonnxruntime.a; done
rm -rf $HERE/onnxruntime.xcframework
xcodebuild -create-xcframework -library $TMP/ios-arm64/libonnxruntime.a -headers $TMP/headers -library $TMP/ios-arm64_x86_64-simulator/libonnxruntime.a -headers $TMP/headers -output $HERE/onnxruntime.xcframework
cp $TMP/LICENSE $HERE/onnxruntime-LICENSE.txt
