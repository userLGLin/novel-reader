import 'kankeshuzhai_source.dart';
import 'source_base.dart';
import 'yuedusk_source.dart';

/// 按 sourceName 取对应书源适配器（老书 sourceName 为空 → yuedusk）
SourceAdapter adapterFor(String? sourceName) {
  switch (sourceName) {
    case 'kankeshuzhai':
      return KankeshuzhaiAdapter();
    case 'yuedusk':
    default:
      return BookSourceAdapter();
  }
}
