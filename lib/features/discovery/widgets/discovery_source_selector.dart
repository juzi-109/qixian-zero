import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/enums.dart';
import '../../../theme/app_motion.dart';
import '../discovery_controller.dart';

class DiscoverySourceSelector extends ConsumerWidget {
  const DiscoverySourceSelector({
    super.key,
    required this.sources,
  });

  final List<MusicSource> sources;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedDiscoverySourceProvider);
    final selectedIndex = math.max(0, sources.indexOf(selected));
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Container(
        key: const ValueKey('discovery-source-filter'),
        height: 38,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.22),
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth / sources.length;
            final indicator = DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(9),
              ),
            );
            return Stack(
              children: [
                AnimatedPositioned(
                  left: selectedIndex * width,
                  top: 0,
                  bottom: 0,
                  width: width,
                  duration: reduceMotion ? Duration.zero : AppMotion.medium,
                  curve: AppMotion.emphasized,
                  child: indicator,
                ),
                Row(
                  children: [
                    for (final source in sources)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: selected == source,
                          child: InkWell(
                            key: ValueKey('discovery-source-${source.code}'),
                            borderRadius: BorderRadius.circular(9),
                            onTap: () =>
                                ref
                                        .read(
                                          selectedDiscoverySourceProvider
                                              .notifier,
                                        )
                                        .state =
                                    source,
                            child: Center(
                              child: Text(
                                source.label,
                                maxLines: 1,
                                overflow: TextOverflow.fade,
                                softWrap: false,
                                style: TextStyle(
                                  color: selected == source
                                      ? scheme.onSecondaryContainer
                                      : scheme.onSurfaceVariant,
                                  fontSize: 11.5,
                                  fontWeight: selected == source
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  height: 1,
                                  letterSpacing: 0,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
