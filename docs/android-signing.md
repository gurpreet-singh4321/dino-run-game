# Android release signing

## Google Play upload key mismatch — unresolved

The latest Play Console AAB error requires upload certificate SHA1
`A1:24:CF:58:6C:3C:F5:70:AC:81:52:AD:46:DA:3E:A6:50:83:10:E2`.
The local keystore and generated releases use `07:8C:...:5A:73` instead.
The earlier APK error required the latter certificate; these errors may refer
to separate app-signing and upload keys. Confirm both entries on Play Console's
Play app signing page. The current AAB cannot be accepted under the existing
upload-key registration. The earlier CORRECT filenames only indicate matching
the APK error, not matching the newly reported AAB requirement.

Resolve by restoring the private keystore for A1:24 (and updating the Gradle
fingerprint guard and credentials), or by requesting an upload key reset in
Play Console. A public certificate for the current local key is exported to
`build/app/outputs/bundle/release/upload_certificate.pem` for a reset request.
Exporting it does not change Play Console; wait for Google to confirm a reset
before uploading with this key. No private key is included in the PEM.

## Local APK signing evidence

The existing app requires certificate SHA1
`07:8C:6F:6F:E9:70:1D:FA:7A:09:DF:A2:C5:C9:46:96:F7:BE:5A:73`.
The local `android/app/upload-keystore.jks` contains this certificate under
alias `upload`; credentials remain in ignored `android/key.properties`.
Preserve and securely back up these files. Do not generate a replacement key
for ordinary updates or commit signing credentials.

Release builds verify the configured certificate and reject missing signing
credentials instead of falling back to debug signing.

2026-11-28: `flutter build apk --release` succeeded. Android SDK `apksigner
verify --verbose --print-certs build/app/outputs/flutter-apk/app-release.apk`
passed (v2 signature) and confirmed the required certificate above.
The APK present before rebuilding was signed with a local debug certificate.
The user-reported rejected upload used a different certificate again; upload
the rebuilt file, not an older APK copy.
