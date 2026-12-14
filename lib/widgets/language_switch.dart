import 'package:flutter/material.dart';

import '../language_manager.dart';
import '../theme/app_theme.dart';

/// Compact EN / मराठी segmented language toggle suitable for AppBars and headers.
class LanguageSwitchButton extends StatelessWidget {
  final LanguageManager? languageManager;
  final bool onDarkBackground;

  const LanguageSwitchButton({
    super.key,
    this.languageManager,
    this.onDarkBackground = false,
  });

  @override
  Widget build(BuildContext context) {
    final lang = languageManager ?? LanguageScope.of(context);

    return AnimatedBuilder(
      animation: lang,
      builder: (context, _) {
        final isMr = lang.isMarathi;
        final containerColor = onDarkBackground
            ? Colors.white.withValues(alpha: 0.16)
            : AppColors.primaryTint;
        final borderColor = onDarkBackground
            ? Colors.white.withValues(alpha: 0.32)
            : AppColors.border;

        return Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: containerColor,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _SegmentOption(
                label: 'EN',
                selected: !isMr,
                onDarkBackground: onDarkBackground,
                onTap: () => lang.setMarathi(false),
              ),
              _SegmentOption(
                label: 'मराठी',
                selected: isMr,
                onDarkBackground: onDarkBackground,
                onTap: () => lang.setMarathi(true),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SegmentOption extends StatelessWidget {
  final String label;
  final bool selected;
  final bool onDarkBackground;
  final VoidCallback onTap;

  const _SegmentOption({
    required this.label,
    required this.selected,
    required this.onDarkBackground,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final activeBg = onDarkBackground ? Colors.white : AppColors.primaryMedium;
    final activeText = onDarkBackground ? AppColors.primary : Colors.white;
    final inactiveText =
        onDarkBackground ? Colors.white : AppColors.textPrimary;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? activeBg : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected ? activeText : inactiveText,
          ),
        ),
      ),
    );
  }
}
