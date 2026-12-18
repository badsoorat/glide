import Foundation

/// "Use my Claude plan" (personal build only): the brain plans through the
/// Claude Code CLI the user installed and signed in with (`claude auth login`),
/// as `claude -p`, locked down to text only (src/freefall/providers/claude_plan.py).
/// The app never reads the Claude sign-in; the signed-in card comes from
/// `claude auth status` (AgentAccounts). The original project leaves this out
/// because Anthropic does not let other apps offer a Claude plan to their
/// users: keep this build to yourself.
public enum ClaudePlan {
    /// The name in the provider list (BrainLaunch.providers) and in UserDefaults.
    public static let providerName = "Claude plan"
}
