import 'package:flutter/cupertino.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Plain-language privacy explanation shown during onboarding and in Settings.
class PrivacyPoints extends StatelessWidget {
  const PrivacyPoints({super.key});

  static const points = [
    (
      CupertinoIcons.device_phone_portrait,
      'Stored on your device',
      'Your notes and tasks live on this device. Nothing is sent to our servers.',
    ),
    (
      CupertinoIcons.cloud,
      'iCloud is your choice',
      'If you turn on sync, your data travels through your private iCloud account, which only you can access.',
    ),
    (
      CupertinoIcons.eye_slash,
      'No tracking, no ads',
      'We don\'t use analytics, advertising identifiers or third-party trackers.',
    ),
    (
      CupertinoIcons.person_crop_circle_badge_checkmark,
      'Minimal sign in',
      'Sign in with Apple shares only what you allow. You can hide your email or stay a guest.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      children: [
        for (final (icon, title, body) in points)
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, color: c.accent, size: 20),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppType.headline.copyWith(color: c.ink)),
                      const SizedBox(height: 2),
                      Text(body, style: AppType.subhead.copyWith(color: c.inkSecondary)),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
