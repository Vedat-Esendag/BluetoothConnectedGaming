import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:bluetooth_connected_gaming/shell/widgets/glass.dart';
import 'package:flutter/material.dart';

/// A picture of the game, with a sheet of choices over its lower edge.
class LobbyLayout extends StatelessWidget {
  const LobbyLayout({
    required this.picture,
    required this.isFullBleed,
    required this.sheet,
    super.key,
  });

  final Widget picture;

  /// Whether [picture] fills the screen behind the sheet, or is an object to
  /// stand in the space above it.
  final bool isFullBleed;

  final Widget sheet;

  /// Between the sheet and the edges of the phone.
  static const double _gap = NearPlaySpacing.sm;

  /// The sheet never covers the picture completely.
  static const double _largestSheet = 0.72;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (isFullBleed)
            picture
          else
            SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  height: constraints.maxHeight * 0.4,
                  child: Padding(
                    padding: const EdgeInsets.all(NearPlaySpacing.xl),
                    child: picture,
                  ),
                ),
              ),
            ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              constraints: BoxConstraints(
                maxWidth: 480,
                maxHeight: constraints.maxHeight * _largestSheet,
              ),
              padding: const EdgeInsets.all(_gap),
              child: Glass(
                color: isFullBleed ? NearPlayColors.sheet : NearPlayColors.fill,
                borderRadius: NearPlayRadius.sheetBorder,
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(NearPlaySpacing.xl),
                    child: sheet,
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: NearPlaySpacing.lg,
                ),
                child: GlassButton(
                  icon: Icons.arrow_back_ios_new,
                  label: 'All games',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
