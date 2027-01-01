# Connect Google Sheets

You do this once. It is free with an ordinary Gmail account and needs no billing account. Google's menus change now and then, so names may differ slightly.

The app contains no client ID and no secret. Google recognises it by its package name and its signing key.

## 1. Create a project

1. Open <https://console.cloud.google.com> and sign in with your Gmail account.
2. Create a project, for example "Reason Today". If billing is offered, skip it.
3. Under **APIs & Services > Library**, find **Google Sheets API** and enable it.

## 2. Set up the consent screen

1. Open **Google Auth Platform** (formerly "OAuth consent screen") and start.
2. Enter the app name "Reason Today" and your email address.
3. Choose the audience:
   - **Personal**, if it is offered to you. According to Google's help page, personal apps need no verification, show no warning and have no 7-day limit.
   - Otherwise **External**. Then open **Audience** and choose **Publish app**, so that the status is *In production*. In *Testing*, Google ends the access after 7 days.
4. Under **Data Access**, add these scopes:
   - `https://www.googleapis.com/auth/spreadsheets`
   - `https://www.googleapis.com/auth/userinfo.email`

With an unverified *External* app, Google shows the warning "Google hasn't verified this app" when you connect. This is your own app: choose **Advanced**, then continue. Google's help page lists personal use by fewer than 100 people you know as an exception to verification.

Google offers no permission for a single pasted spreadsheet. The app therefore asks for access to spreadsheets in general, but only opens the one you choose. The email address is only used to show which account is connected.

## 3. Create the Android client

1. Under **Clients**, choose **Create client**, type **Android**.
2. Package name: `com.reasontoday.reason_today`
3. SHA-1 fingerprint of the key your APK is signed with:

```powershell
& 'C:\Program Files\Eclipse Adoptium\jdk-17.0.17.10-hotspot\bin\keytool' -list -v -keystore "$env:USERPROFILE\.android\debug.keystore" -alias androiddebugkey -storepass android
```

   If you created your own key, use its file and alias instead. To use both kinds of builds, create one Android client for each fingerprint.

4. Save. It can take a few minutes to work. The app does not have to be rebuilt.

## 4. Connect the app

1. Create an empty spreadsheet in Google Sheets. Do not share it.
2. In the app: **Settings > Connect Google Account**, and allow the access.
3. Paste the link of the spreadsheet and choose **Open spreadsheet**.
4. Choose the worksheet. "Daily Statements" is created if it does not exist.
5. Check the counts, choose how the first sync should go, and start.

## Check that it works

- Save a statement. It appears in the sheet within a few seconds.
- Turn on flight mode, edit it, and turn flight mode off. The change follows.
- Delete it. The text disappears from the sheet and *Deleted At* is filled in.

## Costs and limits

Google states that the Sheets API can be used at no additional cost. Its limits are 300 read and 300 write requests per minute for a project, and 60 each per user. One sync uses two to four. Above a limit, the app waits and tries again.

## Undo

**Settings > Disconnect** stops syncing. Your statements stay on the phone and in the sheet. To remove the permission completely, also open <https://myaccount.google.com/connections>.
