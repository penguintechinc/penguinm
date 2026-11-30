# Preserve the native JNI bridge class and all four external entry points registered against
# Java_io_waddlebot_gazer_pipeline_sources_JniUvcNativeBridge_* in libgazer_uvc.so.
-keep class io.waddlebot.gazer.pipeline.sources.JniUvcNativeBridge { *; }

# Preserve any class or member explicitly annotated with @androidx.annotation.Keep.
-keep @androidx.annotation.Keep class * { *; }
-keepclassmembers class * {
    @androidx.annotation.Keep *;
}

# Preserve native JNI methods across the application so R8 never renames or strips them.
-keepclasseswithmembernames,includedescriptorclasses class * {
    native <methods>;
}
