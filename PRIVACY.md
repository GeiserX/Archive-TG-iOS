# Privacy Policy: Archive TG for iOS

Archive TG is a read-only reader for an Archive-TG server that you run yourself. The app asks only the servers you enter for your archives, and sends nothing to the developer. The one other service it contacts by itself is Apple Maps, to draw the map of a location. It has no developer server, no accounts of its own, no ads, no analytics and no tracking, and we never sell or share data.

## What the app sends, and where

- **To your server.** The address is the one you type or paste. When you sign in, the app sends it your username and password, or the share link's token. Then it sends the requests that read your chats, messages, media and search results. Everything it shows comes from that server, except Apple's maps. When you keep several archives, the app sends requests only to the server of the open one. A saved one hears from the app when you open it or sign out of it. While you add an archive, the app also asks the server that you typed: once to see what it is, and then to sign in. Each login goes only to its own server. If your server sends a request on to another address, the app follows it there without the login. It does not pass on a password or a share link's token.
- **To Apple Maps, for a location without an archived map picture to show.** The picture can be missing, fail to load, or be off limits because your login may not download files. When such a message is on the screen, in the demo too, the app shows a map of the place, and iOS loads that map from Apple. Apple then receives the area of the map. The app adds no name, message or login. When there is an archived picture, but Low Data Mode holds it back or your server asked the app to wait, the app draws a plain pin and asks Apple for nothing.
- **Outside the app, when you tap.** A location opens in Apple Maps with its exact point and, for a venue, its name. A link opens in your browser, your mail app or the app it belongs to. A file you share goes where you send it.
- **Never to the developer.** The app contains no analytics, crash reporting, advertising or tracking code, and it sends nothing to us. We never see your server's address, your login or your archive.
- **Never to Telegram.** The app does not contact Telegram. Your server made the backup; the app only reads it.

## What stays on your iPhone

- **Your archives.** For each archive that you add, the app keeps an entry in the iOS Keychain, on this device only and never synced. It holds the server's address, the session cookie, the username or the label of the share link, what the login may do, and the date you added it. Your password and share token are never stored. For a share link the same entry also holds a fingerprint of the token (its SHA-256 hash), so that the app knows the same link again. It stays on this device, and nobody can sign in with it.
- **The last server address and username,** so the connect and sign-in screens can fill them in. The app also keeps a marker that it has run before, a marker that it has made a list, and that list, with a random number for each archive. The list says which one is open and what the app still has to delete. It holds no address and no name. These are kept in the app's settings on this device.
- **A cache of media.** Photos, thumbnails and files you open are kept in the app's cache so they load faster. The app asks your server each time before it shows a cached copy. A picture that you saw since you opened the app can show at once, or stay on the screen, while the app asks again or your server does not answer. If your server refuses the picture, it goes. If your server refuses only the full-size original, the picture that is already on the screen stays.

When you switch to another archive, the app removes the cache and the downloaded files of the one before. If iOS does not let it delete a file, it tries again when an archive opens next or the app starts next. The entry stays, so you need no password to come back.

When your server says that a session has ended, the app deletes its cookie at once. If iOS does not let it, the app does not use the cookie again and tries to delete it at each start. A cookie can also expire while its archive is closed. The app does not send it any more. It deletes it when you tap that archive or sign out of it, or when the app starts next. The entry stays until you sign in again or sign out of it.

If the app's list of archives is lost or damaged, the app does not know any more which sessions you ended. So it deletes the cookie of every entry and the last server address and username. Each archive then asks you to sign in again. The servers are not told, so a session can stay active there until it expires.

When you sign out of an archive, the app removes its entry and asks its server to end the session. If it was the open one, the cache and downloaded files go too, with the same second try for a file that iOS does not delete. If iOS does not let the app delete the entry from the Keychain, the app does not use it again. It tries to delete it at each start. The request to the server can fail too. If the server doesn't confirm it, the session may stay active there until it expires. The app says so until you close it, sign in there again, or sign out of another archive. The last server address and username stay, and so do copies that you saved or shared outside the app.

With two or more archives there is also Sign Out of All. It does this for every archive, and it removes the last server address and username. If iOS does not let the app read an entry, the app cannot ask that server to end the session, and it says so. Use it before you give the device to someone else. With one archive, Sign Out leaves the last address and username on the device. To remove them too, delete the app after you sign out. Settings also has Clear Cache.

Deleting the app removes everything except those copies and the Keychain entries. The next time the app is installed and opened, it asks each server to end its session and removes the entries. If iOS does not let it, it tries again at the next start.

## Your server

Your server's owner decides who can sign in, what each login can see, and how long sessions last. What your server records is governed by how its owner set it up, not by this app.

## Contact

Questions and requests: https://github.com/GeiserX/Archive-TG-iOS/issues

Last updated: December 2026.
