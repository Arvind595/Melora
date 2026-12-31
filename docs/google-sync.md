# Google sync

Melora keeps one library on your phone and your PC through your own Google Drive. There is no Melora server. The app writes to a hidden folder that Google Drive gives each app (`appDataFolder`). It can't see any other file in your Drive, and the folder doesn't show up among your files.

Google wants every app that signs people in to be registered once. That takes about ten minutes and is free. You do it once for the project, not for each device or person.

## 1. Make a project

1. Open [console.cloud.google.com](https://console.cloud.google.com/) and sign in with the Google account that should own the app.
2. Open the project list at the top, choose **New project**, call it `Melora` and create it. Make sure it is selected afterwards.
3. Open [the page of the Google Drive API](https://console.cloud.google.com/apis/library/drive.googleapis.com) and press **Enable**.

## 2. Put the website online

Google only publishes an app that has a public home page and a privacy policy. Melora's website has both, see [Publish the website](releases.md#publish-the-website). Do that first.

## 3. Say what the app is

1. Open **Google Auth Platform** from the menu and press **Get started**.
2. Enter `Melora` as the name and choose your address for support. Google shows it to people who sign in. Under **Audience** choose **External**. Enter your address as the contact, agree to the policy, and create it.
3. Open **Branding** and enter these. Leave the logo empty, because with one Google wants to review the app first.

   | Field | Value |
   | --- | --- |
   | Application home page | `https://arvind595.github.io/Melora/` |
   | Application privacy policy link | `https://arvind595.github.io/Melora/privacy.html` |
   | Authorised domains | `arvind595.github.io` |

4. Open **Data Access**, press **Add or remove scopes**, and enter this one in the field at the bottom of the list. Confirm with **Update**, then **Save**.

   ```
   https://www.googleapis.com/auth/drive.appdata
   ```

   Google counts it as not sensitive, so the app needs no review for it.
5. Open **Audience** and press **Publish app**. While an app is in testing, only testers can sign in, and Google signs them out after seven days.

## 4. Add the two apps

Open **Clients** and create two of them.

**Windows**

1. Choose **Desktop app** as the type and call it `Melora for Windows`.
2. Download the JSON file right away, since Google shows the secret only once.
3. Save it as `melora/assets/config/google_oauth.json`. Git ignores it. For releases, add its content as the secret `GOOGLE_OAUTH_JSON`, as described in [Releases](releases.md).

**Android**

1. Choose **Android** as the type and call it `Melora for Android`.
2. Enter the package name `com.arvind595.melora`.
3. Enter the SHA-1 fingerprint of the key that signs the app. For `artifacts/android-build/debug.keystore` it is:

   ```
   29:61:27:20:F0:DA:82:D9:1B:45:20:24:08:3C:E4:3D:CC:C9:A0:C4
   ```

   There is nothing to download. Google knows the app by its name and key.

Both have to be in the same project. Only then do they share the folder in Drive.

A build that is signed with another key needs an Android client of its own. This prints the fingerprint of a key:

```powershell
& "$env:ProgramFiles\Android\Android Studio\jbr\bin\keytool.exe" -list -v -keystore artifacts\android-build\debug.keystore -storepass android
```

## 5. Build and sign in

Build the app again, so that it contains the new file, then choose **Sign in** in Melora. It can take a few minutes until Google knows a new client.

On Windows the browser opens for signing in. On Android you pick one of the phone's accounts.

## How it works

- Every change carries a time stamp per field. When two devices change the same song, the newer value of each field wins: a rating from the phone and a note from the PC both stay. Removed songs stay removed.
- Each device writes its own file into the folder and reads those of the others, so two devices never overwrite each other.
- Changes go up a few seconds after you make them. Melora looks for those of other devices when it opens, when you come back to it, and every few minutes while it is open.
- Without a connection everything keeps working. Changes wait.
- What syncs: songs, albums, artists, movies, TV shows, what you watched or want to watch, sets, ratings, tags, notes, links, and your music services. How the app looks stays with each device, and so do your keys for TMDB and OMDb.
- Melora 1.0 doesn't know movies and TV shows. It leaves them alone, and they appear once it is updated.
- On Windows the sign-in is stored so that only your Windows user can read it. On Android the system keeps it.
- Signing out leaves the library on the device. **Delete cloud copy** in the account panel removes the copy in Drive. You can also do that in Drive under **Settings → Manage apps**.

## When it doesn't work

| Message | What helps |
| --- | --- |
| This copy of Melora can't sign in yet | The JSON file was missing when the app was built. See step 4. |
| Google doesn't recognise this copy of Melora | The Android client has another package name or fingerprint, or the client is only a few minutes old. |
| The Google Drive API is switched off | See step 1. |
| Signed out after a week | The app is still in testing. Publish it, see step 3. |
| Sync needs you | Google ended the sign-in, for example after a new password. Sign in again. |
