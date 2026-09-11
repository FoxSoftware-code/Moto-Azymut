plugins {
    id("com.android.application")
    // MainActivity jest w Kotlinie, wiec wtyczka Kotlina musi byc zadeklarowana
    // wprost - bez niej `kotlin { compilerOptions }` nie ma sie do czego odniesc,
    // a build wywala sie juz na kompilacji samego skryptu.
    id("org.jetbrains.kotlin.android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Silnik offline buduje sie ze zrodel, wiec wchodzi tylko wtedy, gdy submoduly
// sa zainicjowane (`git submodule update --init --recursive`). Warunkiem jest
// obecnosc zrodel, a nie flaga: `git clone` bez --recursive ma dawac aplikacje
// dzialajaca jak wczesniej, w kilka minut, a nie blad builda. UI mowi wtedy
// wprost, ze ta wersja aplikacji nie ma silnika routingu - dokladnie tak samo
// brak tippecanoe w pipelinie odbiera jedna warstwe mapy, a nie caly build.
val valhallaSources = file("../../native/third_party/valhalla/CMakeLists.txt")
val nativeEngine = valhallaSources.exists()

android {
    namespace = "org.motorouter.moto_router"
    compileSdk = 36
    ndkVersion = "27.0.12077973"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "org.motorouter.moto_router"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // Od Fluttera 3.29 to wlasciwosci, a nie funkcje. Stara forma
        // (`flutter.versionCode()`) wywala kompilacje skryptu Gradle'a -
        // stad dolna granica SDK w pubspec.yaml.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        if (nativeEngine) {
            externalNativeBuild {
                cmake {
                    // c++_static, bo .so jest jedyna biblioteka natywna w aplikacji
                    // i nie ma z kim dzielic runtime'u C++.
                    arguments += listOf("-DANDROID_STL=c++_static")
                    // Samo ndk.abiFilters nie wystarcza: przy `flutter build apk`
                    // (fat APK) do builda wracaja armeabi-v7a i x86_64, a CMake
                    // probuje zbudowac Valhalle dla kazdego z nich - godziny
                    // kompilacji pod ABI, ktorego i tak nie wspieramy.
                    abiFilters += listOf("arm64-v8a")
                }
            }
            ndk {
                // Bez armeabi-v7a: kafle routingu czyta sie przez mmap, a 32-bitowa
                // przestrzen adresowa konczy sie na regionie wielkosci wojewodztwa.
                // Telefon bez arm64 dostaje aplikacje bez silnika offline, nie awarie.
                abiFilters += listOf("arm64-v8a")
            }
        }
    }

    if (nativeEngine) {
        externalNativeBuild {
            cmake {
                path = file("../../native/valhalla_ffi/CMakeLists.txt")
                version = "3.22.1"
            }
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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
