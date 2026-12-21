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

# Release omits only the unused multi-process DataStore JNI binary.
# Forbid optimization/merging of these classes so live code cannot be hidden
# from checkdiscard. If needed, restore the .so before relaxing these checks.
-keep,allowshrinking class androidx.datastore.core.NativeSharedCounter** { *; }
-keep,allowshrinking class androidx.datastore.core.SharedCounter** { *; }
-keep,allowshrinking class androidx.datastore.core.MultiProcessCoordinator** { *; }
-checkdiscard class androidx.datastore.core.NativeSharedCounter** { *; }
-checkdiscard class androidx.datastore.core.SharedCounter** { *; }
-checkdiscard class androidx.datastore.core.MultiProcessCoordinator** { *; }
