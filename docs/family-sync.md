# Family sync

Both parents' iPhones and iPads share the same readers, progress, stars, trophies, skips, practice
words (say + spell), settings, screen time and reward history through the family's own iCloud.
There is no Pagewing server.

## How it works

- **Zone.** The parent who sets up the family owns a CloudKit zone, PagewingFamily, in their private
  database (container iCloud.com.innovativeholdings.pagewing). Their other devices on the same Apple
  Account find it and sync by themselves.
- **Share.** The zone is shared with a zone-wide CKShare. The other parent accepts the invite link
  with their own Apple Account; their devices read and write the zone through the shared database,
  and their other devices find it by themselves too.
- **Engine.** CKSyncEngine (iOS 17+). The family file on the device stays the source of truth for the
  screens; the app works offline and sends changes when it can. CloudKit pushes (remote-notification
  background mode) bring changes in within seconds.
- **Records.** One record type, PWItem, with one encrypted field, payload (the JSON of one child,
  story read, ledger line, star trade, wallet, practice word, trophy, AI story, or the family
  settings). Record names are kind_id. Encrypted fields mean names and progress are end-to-end
  encrypted for accounts with Advanced Data Protection and encrypted at rest otherwise.
- **Merging** (PagewingCore/FamilySync.swift, tested in FamilySyncTests):
  - Stories read, ledger lines (screen time, money), star trades and trophies are unions of entries
    with unique ids, never totals, so two devices giving minutes at once add up.
  - Wallets (banked skips, practice bonus stars/XP) are per-device grow-only counters
    (WalletCounter) merged by max per device: no skip or star is lost or counted twice.
  - Practice words merge their say and spell sessions; mastery keeps the earliest date; the same word
    added on two devices becomes one entry.
  - Profiles, settings and AI stories merge field by field against the last synced copy: two people
    changing different fields both win; the same field changed on both sides goes to the later write,
    except a reader's level, which takes the higher.
  - A deletion (undo a gift, delete a reader) wins over a concurrent edit.
- **Joining with readers already on the device.** The parent picks Merge (default) or Use only the
  family's readers. Merge folds the device's data in after the family's has arrived; readers with the
  same first name become one child and nothing is counted twice. The other choice keeps a backup in
  Application Support/Pagewing/Sync.
- **Not synced:** the parent PIN and AI story key (Keychain, per device), and voice audio (never
  stored at all).

## One-time Apple setup (account holder)

1. **iCloud container.** developer.apple.com › Certificates, Identifiers & Profiles › Identifiers ›
   filter **iCloud Containers** › + › iCloud Containers › Description "Pagewing", Identifier
   iCloud.com.innovativeholdings.pagewing › Continue › Register.
2. **Assign it to the App ID.** Identifiers › App IDs › com.innovativeholdings.pagewing › iCloud
   (already ticked, CloudKit) › Edit/Configure › tick iCloud.com.innovativeholdings.pagewing › Continue › Save
   (confirm the profile warning). Push Notifications is already on.
3. **Schema.** icloud.developer.apple.com › CloudKit Console › iCloud.com.innovativeholdings.pagewing ›
   Schema › Record Types (Development) › + › name PWItem › add field payload, type **Encrypted Bytes**
   (Bytes with encryption) › Save. Then **Deploy Schema Changes…** › Deploy to Production.
   TestFlight builds use the Production environment, which can't create record types on the fly.

The TestFlight workflow tries to sign with iCloud first. Until steps 1–2 are done it can't, so it
signs with push only and sets PWCloudSync=NO, and the app shows "Family sync isn't set up yet"
instead of failing. The next build after the setup has sync on.

## Using it

- **First device (sets up the family):** Parent area › Family & sync › Turn on family sync (new
  families get it automatically after adding the first reader). Then Invite a parent › Send invite.
- **Other parent:** install from TestFlight, open once, then tap the invite link › Open (or Join a
  family on the welcome screen, which explains this). If the device already has readers, choose Merge.
- **Each parent's other devices:** open Pagewing signed in to the same Apple Account; it finds the
  family (or tap Join a family › Look for my family).

Screenshot mode: -PWScreen familysync | familysyncjoined | invite | welcome | join.
