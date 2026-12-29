import FirebaseCore
import FirebaseFirestore
import Foundation

/// Mirrors every captured clip to Firestore under the current user's path. Same fail-open style as `AppAnalytics`:
/// a no-op (never throws, never crashes) when Firebase credentials weren't configured at build time.
enum ClipboardSync {
    /// `clipboard/{userId}/clips/{autoId}`. `userId` is the signed-in Calendar email, else the Mac username.
    static func record(_ text: String, email: String?) {
        guard FirebaseApp.app() != nil else { return }
        let userId = email ?? NSUserName()
        Firestore.firestore()
            .collection("clipboard").document(userId).collection("clips")
            .addDocument(data: ["text": text, "createdAt": FieldValue.serverTimestamp()])
    }
}
