# R8 rules for Citadel. Plugins ship their own consumer rules; these cover
# the app's own platform channel and keep nothing else unnecessarily.

# Platform channel entry points referenced from Flutter by name.
-keep class app.citadel.vault.MainActivity { *; }
-keep class app.citadel.vault.SecurityChannel { *; }

# BiometricPrompt / Keystore crypto objects are resolved via reflection.
-keep class androidx.biometric.** { *; }

# Strip verbose logging from release bytecode entirely.
-assumenosideeffects class android.util.Log {
    public static int v(...);
    public static int d(...);
    public static int i(...);
}
