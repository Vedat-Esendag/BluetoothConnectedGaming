import 'package:bluetooth_connected_gaming/games/pass_the_cup/cup_hand.dart';
import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:flutter/material.dart';

/// Picks a hand to claim: its kind, then its main number. Only hands that beat
/// the [standing] claim can be picked.
class CupClaimPicker extends StatefulWidget {
  const CupClaimPicker({
    required this.standing,
    required this.onClaim,
    super.key,
  });

  final CupHand? standing;

  /// Called with the claim, or null while the player has to wait.
  final ValueChanged<CupHand>? onClaim;

  @override
  State<CupClaimPicker> createState() => _CupClaimPickerState();
}

class _CupClaimPickerState extends State<CupClaimPicker> {
  CupRank? _rank;
  int? _face;

  bool _canClaim(CupRank rank, int face) {
    final hand = CupHand(rank, face);
    return CupHand.all.contains(hand) && hand.beats(widget.standing);
  }

  bool _hasClaim(CupRank rank) => _canClaim(rank, 6);

  void _pickRank(CupRank rank) => setState(() {
    _rank = rank;
    final face = _face;
    if (face != null && !_canClaim(rank, face)) _face = null;
  });

  @override
  Widget build(BuildContext context) {
    final rank = _rank;
    final face = _face;
    final hand = rank == null || face == null ? null : CupHand(rank, face);
    final onClaim = widget.onClaim;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          alignment: WrapAlignment.center,
          spacing: NearPlaySpacing.sm,
          children: <Widget>[
            for (final option in CupRank.values)
              ChoiceChip(
                label: Text(option.label),
                selected: option == rank,
                onSelected: _hasClaim(option) ? (_) => _pickRank(option) : null,
              ),
          ],
        ),
        const SizedBox(height: NearPlaySpacing.sm),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: NearPlaySpacing.sm,
          children: <Widget>[
            for (var option = 1; option <= 6; option++)
              ChoiceChip(
                label: Text('$option', semanticsLabel: cupFaceName(option)),
                showCheckmark: false,
                selected: option == face,
                onSelected: rank != null && _canClaim(rank, option)
                    ? (_) => setState(() => _face = option)
                    : null,
              ),
          ],
        ),
        const SizedBox(height: NearPlaySpacing.md),
        FilledButton(
          onPressed: hand == null || onClaim == null
              ? null
              : () => onClaim(hand),
          child: Text(
            hand == null ? 'Pick a hand to claim' : 'Claim ${hand.label}',
          ),
        ),
      ],
    );
  }
}
