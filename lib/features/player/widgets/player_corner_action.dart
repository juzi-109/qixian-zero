import 'package:flutter/material.dart';

import '../../../theme/app_motion.dart';
import 'player_palette.dart';

/// Small pill action anchored at the bottom-right corner of a player page.
///
/// The lyrics page's translation toggle uses this exact look and position, so
/// the queue page (locate) and the cover page (immersive switch) can sit on the
/// same coordinates without feeling bolted on.
class PlayerCornerAction extends StatelessWidget {
  const PlayerCornerAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = true,
    this.tooltip,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppMotion.medium;
    return Tooltip(
      message: tooltip ?? label,
      child: AnimatedContainer(
        duration: duration,
        curve: AppMotion.emphasized,
        decoration: BoxDecoration(
          color: playerInk(context).withValues(alpha: active ? 0.11 : 0.06),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    color: playerInk(context).withValues(alpha: 0.76),
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  AnimatedSize(
                    duration: duration,
                    curve: AppMotion.emphasized,
                    child: AnimatedSwitcher(
                      duration: duration,
                      switchInCurve: AppMotion.emphasizedDecelerate,
                      switchOutCurve: AppMotion.emphasizedAccelerate,
                      transitionBuilder: (child, animation) {
                        return FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.18),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        );
                      },
                      child: Text(
                        label,
                        key: ValueKey(label),
                        style: TextStyle(
                          color: playerInk(context).withValues(alpha: 0.78),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
