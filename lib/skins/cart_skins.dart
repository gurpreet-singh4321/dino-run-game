import 'dart:ui';

class CartSkin {
  final String id, name;
  final int price;
  final Color? tint;
  const CartSkin(this.id, this.name, this.price, [this.tint]);
}

class CartSkinCatalog {
  static const items = [
    CartSkin('fossil_rover', 'Fossil Cart', 0),
    CartSkin('lagoon_rover', 'Aqua Skiff', 350, Color(0xFF8FE3DC)),
    CartSkin('sunset_rover', 'Dune Buggy', 350, Color(0xFFFFB0A0)),
    CartSkin('dino_hovercraft', 'Hovercraft', 450, Color(0xFF9DF2FF)),
    CartSkin('steam_loco', 'Steam Express', 520, Color(0xFFFFCF7A)),
  ];

  static CartSkin? find(String id) {
    for (final item in items) {
      if (item.id == id) return item;
    }
    return null;
  }

  static ColorFilter? filter(String id) {
    final tint = find(id)?.tint;
    return tint == null ? null : ColorFilter.mode(tint, BlendMode.modulate);
  }
}
