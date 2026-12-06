# Internal TestFlight setup

Use this Flutter directory as the repository root in Codemagic. The browser
prototype sits outside this directory.

| Setting | Value |
| --- | --- |
| App bundle ID | `com.mathfluencylab.mathFluencyLab` |
| Full Access product ID | `com.mathfluencylab.mathFluencyLab.fullaccess` |
| Product type | Non-consumable |
| U.S. price | USD 9.99 |
| Family Sharing | Off |
| Codemagic integration name | `Math Fluency Lab App Store Connect` |
| Workflow | `ios-testflight` |

1. In Apple Developer, register the app's explicit bundle ID. In App Store
   Connect, create the app record with that ID and create the non-consumable
   using the exact product ID above. Enter the U.S. price and localization.
   Check the applicable Paid Apps agreement and complete the required account
   information. Product availability can take time to propagate to testing.
2. Connect the Flutter repository to Codemagic. Add the App Store Connect
   integration using the exact name above and configure App Store distribution
   signing. Keep the API key in Codemagic. Never commit it to the repository.
3. Run **ios-testflight** manually. The workflow checks the app, builds a
   signed IPA, and uploads it to App Store Connect. It does not submit the build
   for external beta review or App Store review. If the app already has builds,
   ensure the workflow's build number is greater than the last uploaded number.
4. After Apple finishes processing, answer any export compliance questions in
   App Store Connect. Add the build to an internal TestFlight group and invite
   the tester. Install it on an iPhone running iOS 26 or later.

## First iPhone test

1. On a fresh install, tap **Start Practice** and confirm the first of ten
   addition questions opens without a PIN. Finish a session, follow **Review**
   when offered, and open **Progress** from Home.
2. In **Practice Settings**, try **Find the Missing Number** for all four
   operations. Confirm the first three questions use a box and question four
   introduces x with an explanation. Check **Progress → Missing numbers**.
   Under **Practice options → Choose Specific Numbers**, pick a single number
   and then several numbers. Check the equations use those choices and that
   selecting a regular range replaces the custom selection. Turn on
   **Automatically show next question** and check that feedback appears before
   the next prompt. Turn it off and check that **Next question** waits for a tap.
3. In **Parent Settings → Purchase & Restore**, confirm the App Store price appears
   and the store sheet opens. Cancel once and confirm starter access still works.
4. Complete the TestFlight sandbox purchase. Re-enter the Parent PIN if the
   app relocked during the Apple sheet. Confirm custom tables and ten minutes
   are available and that the paid unlock survives relaunch.
5. Exercise Restore Purchase with a matching purchase account. Confirm it
   unlocks access, reports an already-active purchase, or leaves access intact
   if the operation fails. Confirm local history is independent of restore.
6. Check device behavior with no connection after a purchase and after a
   cold launch. Check pending approval where the sandbox account allows it.
7. Use a separate test install for clean-restore testing. Deleting the app
   can remove local learner data.

The Android debug simulator remains independent of StoreKit. The app uses
StoreKit on iPhone, including in TestFlight. Production purchase submission
and privacy-policy materials are separate from this internal test.
