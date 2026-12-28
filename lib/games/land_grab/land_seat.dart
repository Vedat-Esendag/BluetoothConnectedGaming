/// The two players, named after the device they play on.
enum LandSeat {
  host,
  guest;

  LandSeat get other => this == host ? guest : host;
}
