import java.io.FileInputStream
import java.util.Properties
import java.security.KeyStore
import java.security.MessageDigest

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.guid.dinorun"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.guid.dinorun"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val hasSigningConfig = keystorePropertiesFile.exists() && 
                           keystoreProperties.getProperty("keyAlias") != null && 
                           keystoreProperties.getProperty("storeFile") != null

    signingConfigs {
        if (hasSigningConfig) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = keystoreProperties.getProperty("storeFile")?.let { file(it) }
                storePassword = keystoreProperties.getProperty("storePassword")
                val signingStore = KeyStore.getInstance(storeFile!!, storePassword!!.toCharArray())
                val certificate = signingStore.getCertificate(keyAlias)
                    ?: throw GradleException("Release signing alias has no certificate.")
                val fingerprint = MessageDigest.getInstance("SHA-1")
                    .digest(certificate.encoded)
                    .joinToString(":") { "%02X".format(it.toInt() and 0xff) }
                check(fingerprint == "07:8C:6F:6F:E9:70:1D:FA:7A:09:DF:A2:C5:C9:46:96:F7:BE:5A:73") {
                    "Wrong release signing certificate: $fingerprint. Restore the original Dino Run Epochs keystore."
                }
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            signingConfig = signingConfigs.findByName("release")
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    doFirst {
        check(keystorePropertiesFile.exists() &&
            listOf("storeFile", "storePassword", "keyAlias", "keyPassword").all {
                !keystoreProperties.getProperty(it).isNullOrBlank()
            }) {
            "Release signing requires android/key.properties and the original Dino Run Epochs keystore."
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.activity:activity:1.10.1")
}
