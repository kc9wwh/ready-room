import Foundation

/// Keeps the channel Members list from snapping back to the top while it scrolls.
///
/// Slack draws a 1px border under the search row once the list is scrolled, which makes the list
/// 1px shorter. While a search or filter is on, Slack's list goes back to its first row whenever
/// its height changes. So each scroll resets itself: scroll, border, shorter list, back to top,
/// no border, and around again. Reserving the border's 1px while the list is at the top keeps the
/// height constant, so nothing resets. Slack still draws the border itself.
enum SlackMembersList {
    static let script = """
    (() => {
      if (document.getElementById('ready-room-members-list')) return;
      const row = '.p-ia_details_popover__members_search_input_wrapper';
      const style = document.createElement('style');
      style.id = 'ready-room-members-list';
      style.textContent = row + ':not(' + row + '--scrolled) { border-bottom: 1px solid transparent; }';
      (document.head || document.documentElement).appendChild(style);
    })();
    """
}
