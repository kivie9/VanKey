# Forgotten VanKey password

This guide explains how to prepare, and how to get back in when you forget your password. Words in **bold** are buttons or entries in the app.

**Locked out right now?** Read [Do this first](#do-this-first), then pick a way in [section 3](#3-pick-a-way-back-in).

## Contents

1. [Terms to know](#1-terms-to-know)
2. [Prepare before you forget](#2-prepare-before-you-forget)
3. [Pick a way back in](#3-pick-a-way-back-in)
4. [Way 1: Recovery by recovery key](#4-way-1-recovery-by-recovery-key)
5. [Way 2: Reset from a device (48 hour wait)](#5-way-2-reset-from-a-device-48-hour-wait)
6. [Vaults without a server account](#6-vaults-without-a-server-account)
7. [Move your data to a new account](#7-move-your-data-to-a-new-account)
8. [Several devices after a password change](#8-several-devices-after-a-password-change)
9. [Messages and warnings in the app](#9-messages-and-warnings-in-the-app)
10. [Common questions](#10-common-questions)

## Do this first

If **any device can still open VanKey** (it is open now, or opens with fingerprint or Windows Hello), then on that device, until you are back in:

- Do **not** tap **Sign out** or **Switch account**.
- Do **not** uninstall the app or clear its data.
- Do **not** change the fingerprint, face or PIN of the device.
- If the vault is open but the device **cannot** reopen it with fingerprint or Windows Hello: do not lock it.

## 1. Terms to know

| Name | What it is | What it does |
|---|---|---|
| **Password** | The password you chose for the account or vault. A server account uses one password both to sign in and to open the vault | Sign in, unlock |
| **Recovery key** | 24 characters given by the app, like `XXXX-XXXX-XXXX-XXXX-XXXX-XXXX`. Shown only **once** | Opens the vault when you forget the password |
| **Fingerprint, Windows Hello** | Your device's own check | Quick unlock on **that device** only. Cannot sign in on another one |
| **Username** | The name of your server account | Needed to sign in or recover on a new device |

VanKey has **no password reset email**. The server and the developer cannot read your vault, so nobody can reset it for you.

On its own, the recovery key **only opens a vault that is on a device or in a backup file**. To use it to get your account back on a new device, [Way 1](#4-way-1-recovery-by-recovery-key) must have been turned on **beforehand**.

## 2. Prepare before you forget

Do this once, while you still know your password:

- [ ] **Keep the recovery key away from your phone and computer**, for example on the [recovery sheet](https://github.com/kivie9/VanKey/blob/main/docs/guide/recovery-sheet.md). Write down your username and server address too.
- [ ] Open **Settings → Account → If you forget your password** and check the two switches below.
- [ ] Turn on unlock with fingerprint or Windows Hello.
- [ ] Sign in on **at least two devices** if you can.
- [ ] Now and then, use **Export and backup → Encrypted backup (.vkv)**.

| Switch | Default | When on |
|---|---|---|
| **Recovery by recovery key** | **On** for new accounts (you can untick it). Older accounts: **off** | Your username and recovery key can set a new password **right away**, from any device |
| **Reset the password from a device** | **On** | A signed-in device that can open the vault can set a new password **after 48 hours**. This switch applies to the whole account |

**Think before turning on recovery by recovery key:** anyone with **both** your username **and** recovery key can take over the account and read the whole vault. Guard the key like a password.

When creating an account, the box **Account recovery with the recovery key** is already ticked. Untick it if you do not want it.

**After updating the app:** unlock with your **password** at least once while online. The app needs that moment to set up "reset from a device". If you forgot your password before updating, that way is not available.

## 3. Pick a way back in

Answer in order and stop at the first yes:

| # | Question | If yes |
|---|---|---|
| 1 | The vault has **no** server account (this device only, Google Drive or a folder), and you can open it or still have the recovery key? | [Section 6](#6-vaults-without-a-server-account) |
| 2 | You have the **latest** recovery key and turned on **Recovery by recovery key** beforehand? | [Way 1](#4-way-1-recovery-by-recovery-key): immediate |
| 3 | A device is still **signed in** and **can open the vault**? | [Way 2](#5-way-2-reset-from-a-device-48-hour-wait): 48 hour wait, same account |
| 4 | A device can still open the vault (including an old one that opens with an old password you remember) but Way 2 is not available? Or you have a `.vkv` backup and know the password or recovery key **from when it was made**? | [Move to a new account](#7-move-your-data-to-a-new-account) |
| 5 | None of the above | **The data cannot be recovered.** Use each service's backup codes to get back in, then make a new vault |

Not sure whether Way 1 was turned on? Just try it. Trying changes and deletes nothing. Several wrong entries will make you wait.

## 4. Way 1: Recovery by recovery key

**You need:** username, latest recovery key, a connection, the right server. The feature must have been turned on **beforehand**.

### 4.1 On a new device

1. On the sign-in screen, check the **Server** line at the bottom, then tap **Forgot password?**.
2. Enter your username and recovery key, tap **Continue**.
3. Enter the new password twice, tap **Continue**.
4. The app shows a **new recovery key**. **Save it.** The old one is about to stop working.
5. Tick **I have saved the recovery key somewhere safe**, then tap **Change password**.

Your synced data is downloaded. Until you tap **Change password**, nothing has changed, so you can go back at any time.

### 4.2 On a device that still has the vault

1. On the lock screen, tap **Forgot password? Use recovery key**, enter the key and tap **Unlock**.
2. When the app asks **Set a new password?**, choose it. If instead it says the server rejected the sign-in, choose **Forgot password** in that dialog.
3. In the card **Use the recovery key (takes effect now)**, tap **Enter recovery key**, then follow steps 2 to 5 of section 4.1.

This also keeps changes on the device that had not synced yet.

**Afterwards:** every other device is signed out. See [section 8](#8-several-devices-after-a-password-change).

## 5. Way 2: Reset from a device (48 hour wait)

**No** old password needed. The account and data stay.

**You need:**

- A signed-in device that can open the vault.
- A way to verify yourself: fingerprint on Android, Windows Hello (face, fingerprint or PIN) on Windows, or the recovery key. An Android phone without fingerprint needs the recovery key.
- A sign-in that stays valid for more than 48 hours. Each sign-in lasts 90 days.

**Why wait?** If someone else gets your device and sends a request, you have 48 hours to cancel it.

### 5.1 Send the request

1. Open **Settings → Account → If you forget your password → Forgot the current password**.
2. In the card **Reset from this device (48 hour wait)**, tap **Send reset request** and verify yourself.
3. The app may ask you to verify again to turn on fingerprint or Windows Hello unlock, so that you can still open the vault in 48 hours. If it says it cannot, continue only if you surely have another way in (the recovery key, or **Never auto-lock**).
4. The app shows when you can set the new password.

### 5.2 While you wait

- Keep the device as described in [Do this first](#do-this-first).
- **Signing in anywhere with the old password cancels the request.** So does changing the password, or confirming it in account settings.
- Only one request per account.

### 5.3 Set the new password

From the time shown, you have **7 days** to finish. After that, send a new request.

1. Open **Forgot the current password** again, **on the same device that sent the request**. If the screen is already open, go back and open it again.
2. Tap **Set a new password**, verify yourself, enter the new password twice, tap **Set**.

The recovery key does **not** change. Every other device is signed out. If you no longer had a recovery key, create a new one now (see [common questions](#10-common-questions)).

### 5.4 When Way 2 is not available

| The app says | Meaning and what to do |
|---|---|
| The server no longer accepts this sign-in, so the password cannot be reset from this device | The device was removed or the sign-in expired. Use Way 1 or [section 7](#7-move-your-data-to-a-new-account) |
| Resetting from a device is turned off for this account | The switch is off, and turning it on needs the password. Use Way 1 or section 7 |
| Not available: this was not set up for the account while you could still enter the password | The app had no chance to set it up before you forgot. Use Way 1 or section 7 |
| Cannot reach the server | Get online, then tap **Try again** |
| The server does not support this yet | Whoever runs the server needs to update it |

## 6. Vaults without a server account

For vaults kept on one device, or synced through Google Drive or a folder. You can reset **right away**.

1. Open the vault. If it is locked, use fingerprint, Windows Hello, or **Forgot password? Use recovery key**.
2. If the app asks **Set a new password?**, choose it. Otherwise open **Settings → Account → Forgot the current password**.
3. Tap **Set a new password**, verify yourself, enter the new password.

If no device can open the vault and you have no recovery key, only an old backup you can still open will help.

## 7. Move your data to a new account

Use this when the old account cannot be reset but a device can still open the vault, or you have a `.vkv` file.

**On the device that can open the vault:**

1. If you no longer have the recovery key: **Settings → Account → Recovery key**, create a new one and **save it**. If asked, choose **Create key, turn recovery off**.
2. **Settings → Data → Export and backup → Encrypted backup (.vkv)** and save the file.

Step 1 asks you to verify yourself. If you forgot both the password and the recovery key, only fingerprint or Windows Hello gets you past it.

**Then, on another device or once you have the file:**

3. Create a **new account** (with another name if the old one still exists) or a new vault.
4. **Settings → Data → Import data → Choose file**, pick the `.vkv` file, and enter the password or recovery key **from when the file was made**.
5. Check the item count and a few 2FA codes, and let sync finish.
6. Only when everything is there, delete the old vault and the file.

Items in the trash and the unlock history are **not carried over**. If you have only one device, do not sign it out until you are sure the file opens; signing out deletes the vault on that device.

## 8. Several devices after a password change

This is the easiest part to get wrong. Other devices **do not learn the new password by themselves**: the vault stored on them stays locked with the **old password** until they sign in again.

| On the other device, the screen shows | Which password to enter |
|---|---|
| **Vault is locked** | The **old password** (or fingerprint, Windows Hello if turned on) |
| **Sign in** or **Sign in to the server** | The **new password** |
| After signing in again | From then on, only the **new password** |

On each other device:

1. Unlock with the **old password**.
2. The app says **The server no longer accepts this sign-in session**. Tap **Sign in again**.
3. Enter the **new password**. Data on the device is kept and merged with the server.

If you do not remember the old password, unlock with the recovery key that device still accepts (if you changed the key but the device has not synced, that is the **old key**).

The other choices in that dialog:

| Button | When to use it |
|---|---|
| **Forgot password** | You do not know the account's current password |
| **Create the account again** | The account **no longer exists** on the server |
| **Export a backup** | You want a copy before deciding |
| **Use only on this device** | You want to stop syncing. The vault on this device stays |
| **Later** | Not decided yet. The reminder bar stays so you can reopen it |

None of the choices in that dialog deletes the vault. **Sign out** in Settings **does delete** the vault on the device.

## 9. Messages and warnings in the app

| Message | Meaning | What to do |
|---|---|---|
| **The device "…" asked to reset the password… Not you? Tap to cancel.** | Another device on your account is waiting to set a new password | If it was you, nothing. If not, tap it, choose **Cancel request** and enter your password, or remove that device under **Signed-in devices**. Then change your password, and change the PIN of any device that may be exposed |
| **Waiting to reset the password; available from …** | This device sent the request | Wait. To drop it, tap it and choose **Cancel request** |
| **You can now set a new password. Tap to continue.** | The wait is over | Do [section 5.3](#53-set-the-new-password) |
| **The server has rejected this device… unlock with the old password** (lock screen) | This device does not have the new password yet | Follow [section 8](#8-several-devices-after-a-password-change) |
| **The key data on the server could not be verified** | The key part on the server was replaced in a way the app cannot trust. Usually a device on an old version just changed the password; it can also mean someone got into the account. The vault on this device is still safe | If you just changed the password or key on an old version, **update that device** and do not repair. Otherwise tap it, choose **Fix from this device**, then change your password |
| **You have not typed your password in a while** / **Do you still have your recovery key?** | Regular reminders (14 days and 90 days). They never block the app | **Check** to test yourself, **Later** to be asked again in 7 days |
| **Only one device is signed in** | If you lose it, there are fewer ways back | Sign in on another device or export a backup |
| **The username and recovery key could not be verified** | Wrong name, wrong or replaced key, wrong server, or Way 1 is not turned on. The app deliberately does not say which | Check each cause. If Way 1 is off, see Way 2 |
| **Wrong username or password** | Often caused by typing the **old password** after changing it | Enter the latest password. Tap the eye button to see what you typed |

## 10. Common questions

**How do I create a new recovery key?**
**Settings → Account → Recovery key**. The old key stops working. If Way 1 is on, you can choose:

| Choice | Needs | Result |
|---|---|---|
| **Keep recovery** | Password and a connection | Way 1 stays on with the new key. If you cancel at the save step, the old key still works |
| **Create key, turn recovery off** | Verifying on the device | For when you forgot the password or are offline. Way 1 stays off until you turn it on with the password |

Backup files made **earlier** still open with the old key.

**I forgot my username too.**
If a device can still open the vault, see the name under **Settings → Account**. With no such device, the account cannot be recovered, because the server cannot remind you of names.

**My fingerprint opens the app, so why reset?**
The fingerprint works only on that device. A new device, a normal password change, or changing the fingerprint on the device needs the password. Reset while the device can still open the vault.

**Can the web app reset a password?**
No. The web app is read-only. Use the Android or Windows app.

**What if someone gets my phone?**
Anyone who can open VanKey on it (for example, knows the PIN) can already read the vault. With Way 2 they can also change the account password after 48 hours if nobody cancels. The warning appears **only inside the app** on devices that are syncing; no email or text is sent. Remove a lost device under **Signed-in devices** as soon as you can. If you do not want this risk, turn off **Reset the password from a device**, and accept losing that way back.

**What should I do when updating?**
Update **all your devices at the same time**. Then unlock with your password once while online.
