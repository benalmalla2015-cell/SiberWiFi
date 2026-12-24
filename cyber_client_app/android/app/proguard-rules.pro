# CyberNet release hardening (CYB-14).
# Dart code is already AOT-compiled; `flutter build/run --obfuscate`
# strips Dart symbols. These rules cover the Android/Java layer.

# Flutter engine + embedding entry points (registered reflectively)
-keep class io.flutter.** { *; }
-keep class dev.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# Host app
-keep class com.saiberwifi.** { *; }

# Play Core deferred-components — referenced by the Flutter engine's
# deferred-component manager but absent unless the app ships dynamic
# feature modules (it doesn't). Warnings only, never loaded.
-dontwarn com.google.android.play.core.**
-dontwarn com.google.android.play.core.splitcompat.SplitCompatApplication
-dontwarn com.google.android.play.core.splitinstall.SplitInstallException
-dontwarn com.google.android.play.core.splitinstall.SplitInstallManager
-dontwarn com.google.android.play.core.splitinstall.SplitInstallManagerFactory
-dontwarn com.google.android.play.core.splitinstall.SplitInstallRequest$Builder
-dontwarn com.google.android.play.core.splitinstall.SplitInstallRequest
-dontwarn com.google.android.play.core.splitinstall.SplitInstallSessionState
-dontwarn com.google.android.play.core.splitinstall.SplitInstallStateUpdatedListener
-dontwarn com.google.android.play.core.tasks.OnFailureListener
-dontwarn com.google.android.play.core.tasks.OnSuccessListener
-dontwarn com.google.android.play.core.tasks.Task

# Every plugin registers through FlutterPlugin — keep implementors.
-keep class * implements io.flutter.embedding.engine.plugins.FlutterPlugin { *; }
-keep class * implements io.flutter.plugin.common.MessageCodec { *; }
-keep class * extends io.flutter.plugin.common.StandardMessageCodec { *; }

# Firebase core/messaging
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.firebase.**
-dontwarn com.google.android.gms.**

# MLKit barcode scanning (mobile_scanner)
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.odml.** { *; }
-dontwarn com.google.mlkit.**
-dontwarn com.google.android.odml.**

# Reflection safety for serializers/enums
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod,Exceptions
-keepclassmembers enum * { *; }
