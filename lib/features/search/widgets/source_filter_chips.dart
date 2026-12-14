import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/enums.dart';
import '../../../core/storage/settings_store.dart';
import '../../../core/ui/widgets/glass_segmented_filter.dart';
import '../search_controller.dart';

class SourceFilterChips extends ConsumerWidget {
  const SourceFilterChips({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(searchControllerProvider).source;
    final settings = ref.watch(settingsProvider);
    final enabled = ref.watch(effectiveSearchSourcesProvider);
    final sources = [
      MusicSource.all,
      ...{...settings.discoverySourceOrder, ...enabled}.where(enabled.contains),
    ];
    return GlassSegmentedFilter<MusicSource>(
      filterKey: const ValueKey('search-source-filter'),
      indicatorKey: const ValueKey('search-source-indicator'),
      segments: [for (final source in sources) (source, source.label)],
      selected: selected,
      itemKeyOf: (source) => ValueKey('search-source-${source.code}'),
      semanticLabelOf: (source) => '${source.label}音乐来源',
      onSelected: (source) =>
          ref.read(searchControllerProvider.notifier).setSource(source),
    );
  }
}
