/// The app's selectable looks (plan STY-01) and the component variants a
/// look can choose. Every style has a light and a dark palette; the theme
/// mode (system / light / dark) is shared by all of them.
library;

/// A selectable look. [nightGlass] is the default and the app's original
/// design (iOS 26 Liquid Glass); [console] and [daylight] are the canvas's
/// directions B and C.
///
/// Until their own values land (STY-05, STY-06) [console] and [daylight]
/// resolve to Night Glass's tokens with their own component variants.
enum AppStyle { nightGlass, console, daylight }

/// The style called [name] ([AppStyle.name], as saved and synced); Night
/// Glass for null or an unknown name.
AppStyle appStyleNamed(String? name) => AppStyle.values.firstWhere(
      (s) => s.name == name,
      orElse: () => AppStyle.nightGlass,
    );

/// How a style rounds its rounded surfaces: Apple's continuous corners
/// (superellipse) or plain circular-arc corners.
enum CornerShape { superellipse, rect }

/// How small labels (section captions, table headers, field labels) are set:
/// in sentence case in the UI family, or in monospaced capitals with
/// tracking ([AppTypography.labelTracking]).
enum LabelStyle { sentence, monoCaps }

/// How the Verify pane shows the fingerprint phrase: numbered tiles, one
/// word per row (01–05), or as a plain sentence.
enum PhraseLayout { tiles, list, sentence }

/// How the pending and history lists show their requests: cards, or rows of
/// a table with column headers.
enum RequestListLayout { cards, table }

/// The shape of the app's buttons: capsules or (barely) rounded rectangles.
enum ButtonShape { pill, rect }

/// How the side rail marks its active tab: an accent underline under the
/// label (Night Glass), a filled cell (Console, mockup B) or a tinted pill
/// (Daylight, mockup C).
enum RailIndicator { underline, cell, pill }

/// The look of the inner switchers ([SegmentedTabs]): a flat track with an
/// inset thumb, a capsule track with a capsule thumb, or text tabs with an
/// underline.
enum SegmentedStyle { track, capsule, underline }
