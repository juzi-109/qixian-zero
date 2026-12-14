import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/enums.dart';
import '../../../core/ui/widgets/glass_segmented_filter.dart';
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
    return GlassSegmentedFilter<MusicSource>(
      filterKey: const ValueKey('discovery-source-filter'),
      segments: [for (final source in sources) (source, source.label)],
      selected: selected,
      itemKeyOf: (source) => ValueKey('discovery-source-${source.code}'),
      semanticLabelOf: (source) => '${source.label}音乐来源',
      liveGlass: false,
      onSelected: (source) =>
          ref.read(selectedDiscoverySourceProvider.notifier).state = source,
    );
  }
}
