group = "dev.mpx.capture"
version = "0.0.1"

buildscript {
    val kotlinVersion = "2.2.20"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:8.11.1")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
    id("kotlin-android")
}

android {
    namespace = "dev.mpx.capture"

    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
        getByName("test") {
            java.srcDirs("src/test/kotlin")
        }
    }

    defaultConfig {
        // Android API 24 is the set's floor (spec, minimum versions).
        minSdk = 24
    }
}

dependencies {
    // Compression before send (ADR 0007): H.264 + AAC through Transformer,
    // which transmuxes when nothing changes.
    implementation("androidx.media3:media3-transformer:1.11.1")
    implementation("androidx.media3:media3-effect:1.11.1")
    implementation("androidx.media3:media3-common:1.11.1")
    // The source's frame times, read as Transformer reads them.
    implementation("androidx.media3:media3-inspector:1.11.1")
    // The source's metadata entries a compression keeps or drops.
    implementation("androidx.media3:media3-container:1.11.1")
    // Round video (ADR 0007): CameraX for the session and preview frames;
    // our GL stage feeds MediaCodec (CameraX's Recorder fixes codec and size).
    implementation("androidx.camera:camera-core:1.6.2")
    implementation("androidx.camera:camera-camera2:1.6.2")
    implementation("androidx.camera:camera-lifecycle:1.6.2")
    // The camera session (ADR 0011): CameraX VideoCapture records regular
    // video (codec and size need no control there, unlike round video).
    implementation("androidx.camera:camera-video:1.6.2")
    // JVM unit tests (src/test): what a compression keeps of the source's
    // metadata.
    testImplementation("junit:junit:4.13.2")
}
