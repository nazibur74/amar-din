# NEXORA

A private money, health and namaz app for Android 8 and newer. It works offline, and your records are encrypted on the phone.

Developed by Nazibur Rahman. © 2026 Nazibur Rahman. All rights reserved.

## 1. Put it on GitHub

GitHub builds the app for you, so you install nothing on your PC.

1. Sign in at https://github.com (make a free account if you have none).
2. Click **+** (top right), then **New repository**. Name it `nexora`, choose **Private**, and click **Create repository**.
3. On the next page, click **uploading an existing file**.
4. Open the `nexora` folder on your PC. Select **everything inside it**, not the folder itself, and drag it onto the page. The `.github` folder must be included.
5. Click **Commit changes**.

Choose **Private**, because the key that signs your app is saved in the repository. Anyone who has that key can make a fake update of your app.

If you already use Git, you can push instead. Run these inside the `nexora` folder, with your own user name in the address:

```powershell
git init -b main
```

```powershell
git add .
```

```powershell
git commit -m "NEXORA 1.0.0"
```

```powershell
git remote add origin https://github.com/YOUR-NAME/nexora.git
```

```powershell
git push -u origin main
```

## 2. Get the APK

1. Open the **Actions** tab. A run called **Build APK** starts by itself. Wait for the green tick.
2. Click the run, scroll to **Artifacts**, and download **nexora-apk**. It is a zip file with `app-release.apk` inside.

If the run has a red cross, click it, open the red step, copy the last 50 lines and send them to Claude.

If there is no run at all, the `.github` folder was not uploaded. Click **Add file > Create new file**, type `.github/workflows/build-apk.yml` as the name, paste in that file from your PC, and commit.

## 3. Install it

1. Send `app-release.apk` to your phone and tap it.
2. If Android asks, allow installing from this source. Play Protect may warn you, because the app is not from the Play Store.
3. In the phone's **Settings > Apps > NEXORA > Battery**, choose **Unrestricted**. On Xiaomi, Redmi, Oppo, Vivo and Realme, also turn on **Autostart**. Without this, the phone may stop steps and reminders.

## 4. First use

1. Enter your name and a password of 8 or more characters.
2. **Write down the recovery code and keep it away from the phone.** If you lose both the password and this code, nobody can open your records.
3. Allow physical activity (steps) and notifications (reminders).
4. **Money:** tap each account and choose **Set the opening balance**.
5. **Profile > Backup:** choose a folder outside the app. Backups kept only inside the app are lost when it is uninstalled.
6. **Profile > Prayer times:** choose your city and compare the times with your mosque.
7. **Namaz > Fasting:** correct the first day of Ramadan when the moon is seen. 9 February 2027 is only the expected date.
8. **Profile > Reminders > Check that reminders work:** send a test reminder.

## 5. Update the app

1. Open **Profile > Backup** and tap **Back up now**.
2. In `pubspec.yaml`, raise the version, for example from `1.0.0+1` to `1.0.1+2`. The number after `+` must go up each time. Write the same version in `lib/developer.dart`.
3. Upload the changed files to GitHub, wait for the build, and install the new APK over the old one. Your records stay.

Do not delete `signing/nexora.keystore` from the repository. Without it, the phone refuses the update and you have to uninstall the app first.

## Good to know

- The step counter needs a small notification that stays on the screen. Android requires it.
- Open the app at least once a month. Reminders are planned 30 days ahead each time.
- Health Connect needs Android 14 or newer.
- Files from **Export** are not encrypted. Backups are.
- Switch between English and Bangla on the login screen or in **Profile > Language**. To improve a Bangla wording, edit `lib/bangla.dart`.

## Build on a PC instead

This needs Git, Flutter and Android Studio (https://docs.flutter.dev/get-started/install) and at least 8 GB RAM. Run in the `nexora` folder:

```powershell
flutter create --platforms=android --org com.nazibur --project-name nexora .
```

Open `android\app\build.gradle.kts`, change `flutter.minSdkVersion` to `26`, then run:

```powershell
flutter test
```

```powershell
flutter build apk --release
```

The app is at `build\app\outputs\flutter-apk\app-release.apk`. It is signed with your PC's own key, so it cannot be installed over a version built by GitHub.
