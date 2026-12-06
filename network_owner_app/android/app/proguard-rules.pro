# Flutter engine + plugins
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**

# Keep annotations & signatures used by plugin reflection
-keepattributes Signature
-keepattributes *Annotation*
-keepattributes EnclosingMethod
-keepattributes InnerClasses

# Flutter platform-channel entry points stay under our own package;
# R8 may rename internals but keep public entry classes readable.
-keep class com.saiberwifi.**.MainActivity { *; }
-keep class com.saiberwifi.**.bridge.** { *; }
-keep class com.saiberwifi.**.receiver.** { *; }

# Kotlin
-keepclassmembers class kotlin.Metadata { *; }
-keep class kotlin.Metadata { *; }
