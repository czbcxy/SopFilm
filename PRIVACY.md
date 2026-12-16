# Privacy Policy for SopFilm (点哪生哪 · SOP 胶片)

Last updated: 2026-12-16

SopFilm ("the Extension") is committed to protecting your privacy. All features of the Extension operate **100% locally** inside your browser.

## 1. Data Collection and Transmission
- **No data is collected or transmitted to external servers.** The Extension does not use analytics, telemetry, tracking pixels, or remote APIs.
- All screen captures (`chrome.tabs.captureVisibleTab`), DOM element inspections, sensitive-region detection, and image/HTML rendering occur entirely on your local device.

## 2. Local Storage Usage
- Captured step screenshots and session metadata are stored temporarily in your browser's local storage (`chrome.storage.local` with `unlimitedStorage`) solely so you can review, edit, blur, and export your SOP guides in the Extension's Workbench.
- You can clear this local data at any time by starting a new recording or removing the Extension.

## 3. Permissions Justification
- **`activeTab` & `scripting`**: Used only when you explicitly click "Start Recording" to capture visible tab screenshots and display the recording HUD on the active webpage.
- **`storage` & `unlimitedStorage`**: Used solely to hold captured frames locally during a recording session before export.
- **Optional Site Permissions (`optional_host_permissions`)**: Requested on demand for the active site origin (`${origin}/*`) when you start recording so the recording HUD can re-attach seamlessly after page navigation within the active recording tab. If declined, single-page recording continues to work via `activeTab`.

## 4. Third-Party Sharing
We do not sell, rent, or share any user data with third parties because no user data ever leaves your device.

## 5. Contact
If you have questions about this Privacy Policy, please open an issue at:
https://github.com/czbcxy/SopFilm/issues
