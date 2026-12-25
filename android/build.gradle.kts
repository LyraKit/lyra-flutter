group = "dev.lyrakit.lyra_editor"
version = "1.0"

plugins {
    id("com.android.library")
}

android {
    namespace = "dev.lyrakit.lyra_editor"
    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        minSdk = 24
    }
}
