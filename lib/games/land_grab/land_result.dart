import 'package:bluetooth_connected_gaming/games/land_grab/land_loop.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_map.dart';
import 'package:bluetooth_connected_gaming/games/land_grab/land_seat.dart';

/// Who took which treasure in one round.
///
/// A treasure inside one loop goes to whoever drew it. One inside both goes to
/// the shorter loop, or to nobody if the loops are equally long. Without that
/// rule, circling the whole map would never lose.
class LandResult {
  factory LandResult(
    LandMap map, {
    required LandLoop? hostLoop,
    required LandLoop? guestLoop,
  }) {
    final shorter = _shorter(hostLoop, guestLoop);
    final owners = <LandSeat?>[];
    var sharedCoins = 0;
    for (final treasure in map.treasures) {
      final inHost = hostLoop?.encloses(treasure.at) ?? false;
      final inGuest = guestLoop?.encloses(treasure.at) ?? false;
      if (inHost && inGuest) {
        owners.add(shorter);
        sharedCoins += treasure.coins;
      } else {
        owners.add(
          inHost
              ? LandSeat.host
              : inGuest
              ? LandSeat.guest
              : null,
        );
      }
    }
    return LandResult._(map, owners, shorter, sharedCoins);
  }

  LandResult._(
    this._map,
    List<LandSeat?> owners,
    this.shorter,
    this.sharedCoins,
  ) : owners = List<LandSeat?>.unmodifiable(owners);

  final LandMap _map;

  /// The owner of each treasure, in map order. Null where nobody took it.
  final List<LandSeat?> owners;

  /// Who drew the shorter loop, or null if neither did.
  final LandSeat? shorter;

  /// Coins that were inside both loops, and so went to [shorter].
  final int sharedCoins;

  /// Coins [seat] took this round.
  int coinsOf(LandSeat seat) {
    var coins = 0;
    for (final (i, treasure) in _map.treasures.indexed) {
      if (owners[i] == seat) coins += treasure.coins;
    }
    return coins;
  }

  static LandSeat? _shorter(LandLoop? host, LandLoop? guest) {
    if (host == null || guest == null || host.length == guest.length) {
      return null;
    }
    return host.length < guest.length ? LandSeat.host : LandSeat.guest;
  }
}
