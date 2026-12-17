-keep class com.tom_roush.pdfbox.** { *; }
-dontwarn org.bouncycastle.**
# PDFBox's documented optional JPEG2000 codec is not packaged; core page copying,
# text and native Android PdfRenderer do not depend on it. Do not suppress other classes.
-dontwarn com.gemalto.jp2.JP2Decoder
-dontwarn com.gemalto.jp2.JP2Encoder

# graphics-path 1.0.1 ships stripped JNI binaries. Only omit them when the
# whole wrapper is dead. Prevent inlining/merging from hiding reachable code.
# If Compose starts using it, restore both the .so and its consumer rules.
-keep,allowshrinking class androidx.graphics.path.** { *; }
-checkdiscard class androidx.graphics.path.** { *; }
