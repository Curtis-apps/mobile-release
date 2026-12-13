# Compose Multiplatform: what the app reads

The adapter passes the build number, the version name and every entry of the environment's
config file (`key=value`) on the command line. The app reads them like this.

## Android (`androidApp/build.gradle.kts`)

```kotlin
android {
    defaultConfig {
        versionCode = (project.findProperty("versionCode") as String?)?.toInt() ?: 1
        versionName = project.findProperty("versionName") as String? ?: "0.0.0"
        buildConfigField("String", "API_URL", "\"${project.findProperty("API_URL") ?: ""}\"")
    }
}
```

Release signing reads the upload keystore from the environment (never from the repo), for
example `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and
`ANDROID_KEY_PASSWORD`. `mobile_release_play` refuses a bundle signed with the debug key.

## iOS (`iosApp/Configuration/Config.xcconfig`)

Leave `CURRENT_PROJECT_VERSION` and `MARKETING_VERSION` to the command line, and expose the config
entries to `Info.plist`:

```
API_URL = $(API_URL)
```

```xml
<key>ApiUrl</key>
<string>$(API_URL)</string>
```

Signing is automatic with the App Store Connect API key: keep `DEVELOPMENT_TEAM` empty or set to
the team in `release.yml`; no profile or certificate is configured in the project.

## Config file (`config/production.properties`)

```properties
# Passed as -PAPI_URL=... to Gradle and API_URL=... to xcodebuild.
API_URL=https://api.example.com
```

Values are build settings, not secrets: anything secret belongs in the CI's secrets and the
app's own runtime configuration.
