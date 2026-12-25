# Releases, update channels and the website

Melora looks at this repository's releases on GitHub once a day.

| Channel | Gets | Example tag |
| --- | --- | --- |
| Stable | Releases that are not marked as a pre-release | `v1.2.0` |
| Beta | Those and pre-releases, whichever is newest | `v1.3.0-beta.1` |

People choose the channel under **Settings → Updates**. A release is only offered when its version is higher than the installed one.

## Set up once

Under **Settings → Secrets and variables → Actions** in the GitHub repository, add these repository secrets:

| Secret | What goes in |
| --- | --- |
| `ANDROID_KEYSTORE` | The signing key, as base64. See below. |
| `ANDROID_KEYSTORE_PASSWORD` | Its password. Leave it out for the existing key, which uses Android's default. |
| `ANDROID_KEY_ALIAS` | Its alias. Leave it out for the existing key. |
| `GOOGLE_OAUTH_JSON` | The content of `melora/assets/config/google_oauth.json`, for signing in on Windows. See [Google sync](google-sync.md). |

Use the key that signed the app you have on your phone now, `artifacts/android-build/debug.keystore`. Android only installs an update that has the same key, and only then the library stays. This puts it on the clipboard:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("artifacts\android-build\debug.keystore")) | Set-Clipboard
```

Keep a copy of that file somewhere safe. It is not in the repository, and without it nobody can update an installed app.

## Make a release

1. Tag the commit and push the tag.

   ```powershell
   git tag v1.1.0
   ```

   ```powershell
   git push origin v1.1.0
   ```

2. The **Release** workflow tests the app, builds it for Android and Windows, and adds the files to a draft.
3. Open the draft under **Releases**, write what is new, and press **Publish**. From then on it is offered to everyone on its channel. The app shows the text as it is, with headings and lists.

To try the build without a release, run the workflow by hand under **Actions** and enter a version.

| File | For |
| --- | --- |
| `Melora-1.1.0-arm64-v8a.apk` | Almost every phone |
| `Melora-1.1.0-armeabi-v7a.apk` | Older 32-bit phones |
| `Melora-1.1.0-x86_64.apk` | Chromebooks and emulators |
| `Melora-1.1.0-windows-setup.exe` | Windows. Installs for one user, without an administrator |
| `Melora-1.1.0-windows-portable.zip` | Windows, to unpack and run. It points to new versions but can't install them |
| `SHA256SUMS.txt` | Checksums |

The app compares each download with the checksum GitHub calculated for it, and throws it away when they differ. The files carry no paid certificate, so Windows shows a warning the first time: **More info → Run anyway**.

## Publish the website

The page in `site/` offers the newest files of both channels and shows sets that were shared as a code. `site/privacy.html` says what Melora does with data. Keep it true when the app changes, since Google sign-in relies on it.

1. In the repository, open **Settings → Pages** and choose **GitHub Actions** as the source.
2. Run **Deploy the website** under **Actions**.

It goes to `https://arvind595.github.io/Melora/`, and the earlier web app to `/Melora/app/`. New releases show up by themselves. If the address ever changes, change `meloraWeb` in `melora/lib/share/share_code.dart` and the host in `AndroidManifest.xml` too, since codes contain it.
