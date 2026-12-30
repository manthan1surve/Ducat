import 'package:flutter/material.dart';

/// Maps Unicode emoji strings to bundled Microsoft Fluent Emoji 3D WebP assets.
/// Source: https://github.com/microsoft/fluentui-emoji (MIT License — see assets/fluent_emojis/LICENSE).
const Map<String, String> kFluentEmojiAssets = {
  // Food & Dining
  '🍔': 'assets/fluent_emojis/hamburger.webp',
  '🍕': 'assets/fluent_emojis/pizza.webp',
  '🍜': 'assets/fluent_emojis/steaming_bowl.webp',
  '☕': 'assets/fluent_emojis/hot_beverage.webp',
  '🍰': 'assets/fluent_emojis/shortcake.webp',
  '🍺': 'assets/fluent_emojis/beer_mug.webp',
  '🍽️': 'assets/fluent_emojis/fork_and_knife_with_plate.webp',
  '🛒': 'assets/fluent_emojis/shopping_cart.webp',
  '🥦': 'assets/fluent_emojis/broccoli.webp',
  // Transport & Travel
  '🚌': 'assets/fluent_emojis/bus.webp',
  '🚗': 'assets/fluent_emojis/automobile.webp',
  '🚕': 'assets/fluent_emojis/taxi.webp',
  '🚇': 'assets/fluent_emojis/metro.webp',
  '🚆': 'assets/fluent_emojis/train.webp',
  '⛽': 'assets/fluent_emojis/fuel_pump.webp',
  '✈️': 'assets/fluent_emojis/airplane.webp',
  '🏨': 'assets/fluent_emojis/hotel.webp',
  '🗺️': 'assets/fluent_emojis/world_map.webp',
  // Shopping & Lifestyle
  '🛍️': 'assets/fluent_emojis/shopping_bags.webp',
  '👕': 'assets/fluent_emojis/t_shirt.webp',
  '👟': 'assets/fluent_emojis/running_shoe.webp',
  '📱': 'assets/fluent_emojis/mobile_phone.webp',
  '💄': 'assets/fluent_emojis/lipstick.webp',
  '💇': 'assets/fluent_emojis/person_getting_haircut.webp',
  '🎁': 'assets/fluent_emojis/wrapped_gift.webp',
  '🎀': 'assets/fluent_emojis/ribbon.webp',
  // Bills, Home & Utilities
  '⚡': 'assets/fluent_emojis/high_voltage.webp',
  '🏠': 'assets/fluent_emojis/house.webp',
  '💡': 'assets/fluent_emojis/light_bulb.webp',
  '💧': 'assets/fluent_emojis/droplet.webp',
  '📶': 'assets/fluent_emojis/antenna_bars.webp',
  '📺': 'assets/fluent_emojis/television.webp',
  '🔄': 'assets/fluent_emojis/counterclockwise_arrows_button.webp',
  '🔧': 'assets/fluent_emojis/wrench.webp',
  '🧹': 'assets/fluent_emojis/broom.webp',
  '🖨️': 'assets/fluent_emojis/printer.webp',
  // Health & Fitness
  '⚕️': 'assets/fluent_emojis/medical_symbol.webp',
  '💊': 'assets/fluent_emojis/pill.webp',
  '🏥': 'assets/fluent_emojis/hospital.webp',
  '🦷': 'assets/fluent_emojis/tooth.webp',
  '🏋️': 'assets/fluent_emojis/person_lifting_weights.webp',
  '🧘': 'assets/fluent_emojis/person_in_lotus_position.webp',
  '🐾': 'assets/fluent_emojis/paw_prints.webp',
  // Entertainment & Education
  '🎮': 'assets/fluent_emojis/video_game.webp',
  '🎬': 'assets/fluent_emojis/clapper_board.webp',
  '🎵': 'assets/fluent_emojis/musical_note.webp',
  '🎧': 'assets/fluent_emojis/headphone.webp',
  '🎉': 'assets/fluent_emojis/party_popper.webp',
  '📚': 'assets/fluent_emojis/books.webp',
  '🎓': 'assets/fluent_emojis/graduation_cap.webp',
  '💻': 'assets/fluent_emojis/laptop.webp',
  // Income & Finance
  '💰': 'assets/fluent_emojis/money_bag.webp',
  '💵': 'assets/fluent_emojis/dollar_banknote.webp',
  '💸': 'assets/fluent_emojis/money_with_wings.webp',
  '💳': 'assets/fluent_emojis/credit_card.webp',
  '🏦': 'assets/fluent_emojis/bank.webp',
  '👛': 'assets/fluent_emojis/purse.webp',
  '📈': 'assets/fluent_emojis/chart_increasing.webp',
  '📊': 'assets/fluent_emojis/bar_chart.webp',
  '🪙': 'assets/fluent_emojis/coin.webp',
  '🤝': 'assets/fluent_emojis/handshake.webp',
  '🧾': 'assets/fluent_emojis/receipt.webp',
  '💎': 'assets/fluent_emojis/gem_stone.webp',
  // Misc
  '📦': 'assets/fluent_emojis/package.webp',
  '💼': 'assets/fluent_emojis/briefcase.webp',
  '❤️': 'assets/fluent_emojis/red_heart.webp',
  '⭐': 'assets/fluent_emojis/star.webp',
  '🛡️': 'assets/fluent_emojis/shield.webp',
  '👶': 'assets/fluent_emojis/baby.webp',
};

/// Normalized lookup table (strips U+FE0F variation selectors so emojis stored
/// with or without variation selectors both match their Fluent asset).
final Map<String, String> _normalizedFluentEmojiAssets = {
  for (final entry in kFluentEmojiAssets.entries)
    _stripVariationSelectors(entry.key): entry.value,
};

String _stripVariationSelectors(String input) =>
    input.replaceAll('\uFE0F', '').replaceAll('\uFE0E', '').trim();

/// Returns the bundled Fluent Emoji 3D asset path for [emoji], or `null` if unmapped.
String? resolveFluentEmojiAsset(String emoji) {
  final direct = kFluentEmojiAssets[emoji];
  if (direct != null) return direct;
  return _normalizedFluentEmojiAssets[_stripVariationSelectors(emoji)];
}

/// Grouped emojis shown in the category icon picker modal.
const List<({String label, List<String> emojis})> kFluentEmojiGroups = [
  (
    label: 'FOOD & GROCERIES',
    emojis: ['🍔', '🍕', '🍜', '☕', '🍰', '🍺', '🍽️', '🛒', '🥦'],
  ),
  (
    label: 'TRANSPORT & TRAVEL',
    emojis: ['🚌', '🚗', '🚕', '🚇', '🚆', '⛽', '✈️', '🏨', '🗺️'],
  ),
  (
    label: 'SHOPPING & LIFESTYLE',
    emojis: ['🛍️', '👕', '👟', '📱', '💄', '💇', '🎁', '🎀'],
  ),
  (
    label: 'BILLS & HOME',
    emojis: ['⚡', '🏠', '💡', '💧', '📶', '📺', '🔄', '🔧', '🧹', '🖨️'],
  ),
  (
    label: 'HEALTH & FITNESS',
    emojis: ['⚕️', '💊', '🏥', '🦷', '🏋️', '🧘', '🐾'],
  ),
  (
    label: 'ENTERTAINMENT & STUDY',
    emojis: ['🎮', '🎬', '🎵', '🎧', '🎉', '📚', '🎓', '💻'],
  ),
  (
    label: 'INCOME & FINANCE',
    emojis: ['💰', '💵', '💸', '💳', '🏦', '👛', '📈', '📊', '🪙', '🤝', '🧾', '💎'],
  ),
  (
    label: 'OTHER',
    emojis: ['📦', '💼', '❤️', '⭐', '🛡️', '👶'],
  ),
];

/// Renders a bundled 3D Microsoft Fluent Emoji if available, falling back
/// gracefully to the native system emoji [Text] for unmapped custom emojis.
class FluentEmoji extends StatelessWidget {
  final String emoji;
  final double size;

  const FluentEmoji(
    this.emoji, {
    super.key,
    this.size = 24,
  });

  @override
  Widget build(BuildContext context) {
    final assetPath = resolveFluentEmojiAsset(emoji);
    if (assetPath != null) {
      final cacheSize = (size * 3).round().clamp(32, 128);
      return Image.asset(
        assetPath,
        width: size,
        height: size,
        cacheWidth: cacheSize,
        cacheHeight: cacheSize,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (context, error, stackTrace) => _buildFallback(),
      );
    }
    return _buildFallback();
  }

  Widget _buildFallback() {
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Text(
          emoji,
          style: TextStyle(fontSize: size * 0.82, height: 1.0),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
