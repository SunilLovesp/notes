import 'package:flutter/material.dart';

import '../core/haptics.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'common.dart';

const _emojis = [
  '📝',
  '📌',
  '💡',
  '🎯',
  '📚',
  '📖',
  '🗓️',
  '✅',
  '💼',
  '🏡',
  '🌿',
  '🌱',
  '🌸',
  '☀️',
  '🌙',
  '⭐️',
  '🔥',
  '✨',
  '🎨',
  '🎵',
  '🎬',
  '📷',
  '✈️',
  '🧭',
  '🏔️',
  '🌊',
  '☕️',
  '🍳',
  '🥗',
  '🏃',
  '🧘',
  '💪',
  '❤️',
  '🧠',
  '💬',
  '📈',
  '💰',
  '🛒',
  '🎁',
  '🔒',
  '🧪',
  '🛠️',
  '💻',
  '📱',
  '🗂️',
  '📁',
  '🔁',
  '👋',
];

/// Returns the chosen emoji, an empty string to remove the icon, or null if dismissed.
Future<String?> pickEmoji(BuildContext context, {bool allowRemove = false}) {
  return showAppSheet<String>(
    context,
    builder: (ctx) {
      final c = ctx.colors;
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, 0, AppSpace.page, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Choose an icon', style: AppType.title3.copyWith(color: c.ink)),
                  ),
                  if (allowRemove)
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, ''),
                      child: Text('Remove', style: AppType.subhead.copyWith(color: c.inkSecondary)),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 8,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                children: [
                  for (final e in _emojis)
                    Pressable(
                      semanticLabel: e,
                      onTap: () {
                        Haptics.selection();
                        Navigator.pop(ctx, e);
                      },
                      haptic: false,
                      child: Center(
                        child: Text(e, style: const TextStyle(fontSize: 26), textScaler: TextScaler.noScaling),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
