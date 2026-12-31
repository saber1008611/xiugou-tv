plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.xiugou.tv"
    compileSdk = 37
    ndkVersion = "28.2.13676358"

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
    }

    kotlin {
        compilerOptions {
            jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_21)
        }
    }

    defaultConfig {
        applicationId = "com.xiugou.tv"
        minSdk = 24
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        ndk {
            abiFilters.clear()
            abiFilters.add("arm64-v8a")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    configurations.configureEach {
        exclude(group = "stax", module = "stax-api")
        exclude(group = "xpp3", module = "xpp3")
        exclude(group = "com.android.support")
        resolutionStrategy {
            force("com.squareup.okhttp3:okhttp:5.5.1")
        }
    }

    packaging {
        resources {
            excludes += listOf(
                "META-INF/DEPENDENCIES",
                "META-INF/LICENSE",
                "META-INF/LICENSE.txt",
                "META-INF/LICENSE.md",
                "META-INF/NOTICE",
                "META-INF/NOTICE.txt",
                "META-INF/NOTICE.md",
                "META-INF/*.kotlin_module",
                "META-INF/versions/9/OSGI-INF/MANIFEST.MF",
            )
        }
    }
}

dependencies {
    implementation(fileTree(mapOf("dir" to "libs", "include" to listOf("*.aar"))))
    implementation(project(":catvod"))
    implementation(project(":quickjs"))
    implementation(project(":chaquo"))
    implementation("androidx.annotation:annotation:1.11.0")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.media:media:1.8.0")
    implementation("com.google.guava:guava:33.8.0-android")
    implementation("com.squareup.okhttp3:okhttp:5.5.1")
    implementation("org.nanohttpd:nanohttpd:2.3.1")
    implementation("com.github.TeamNewPipe:NewPipeExtractor:v0.26.1")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.5")
}

flutter {
    source = "../.."
}

// Automatically strip dev-dependency IntegrationTestPlugin from GeneratedPluginRegistrant.java
// before release Java compilation so `flutter pub get` never breaks release APK builds.
tasks.configureEach {
    if (name == "compileReleaseJavaWithJavac") {
        doFirst {
            val registrant = file("src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java")
            if (registrant.exists()) {
                val content = registrant.readText()
                val cleaned = content.replace(
                    Regex("""\s*try\s*\{\s*flutterEngine\.getPlugins\(\)\.add\(new dev\.flutter\.plugins\.integration_test\.IntegrationTestPlugin\(\)\);\s*\}\s*catch\s*\(Exception e\)\s*\{[^}]*\}\s*"""),
                    "\n",
                )
                if (cleaned != content) {
                    registrant.writeText(cleaned)
                }
            }
        }
    }
}
