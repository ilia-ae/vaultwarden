/// The app's type scale (plan DUO-35): the iOS text styles' default sizes
/// at the "Large" (default) content size, in logical points. Text is never
/// capped: every [Text] still goes through the system's text scaler, so
/// these grow with Dynamic Type / the font-size setting like any other
/// text.
///
/// | token        | pt | iOS text style | used for                          |
/// |--------------|----|----------------|-----------------------------------|
/// | [largeTitle] | 34 | Large Title    | —                                 |
/// | [title1]     | 28 | Title 1        | the glass top bar's title         |
/// | [title2]     | 22 | Title 2        | the Verify pane's device, tiles   |
/// | [headline]   | 17 | Headline/Body  | —                                 |
/// | [subhead]    | 15 | Subheadline    | the top bar's tab labels          |
/// | [footnote]   | 13 | Footnote       | phrase chips, history phrase      |
/// | [caption2]   | 11 | Caption 2      | dense annotations in PIN cells    |
///
/// Caption 2 (11 pt) is the floor: Apple's smallest text style, used only
/// where a label annotates a cell that also carries the value itself (the
/// legacy-mask walk). Nothing in the app is smaller.
abstract final class TypeScale {
  static const double largeTitle = 34;
  static const double title1 = 28;
  static const double title2 = 22;
  static const double headline = 17;
  static const double subhead = 15;
  static const double footnote = 13;
  static const double caption2 = 11;
}
