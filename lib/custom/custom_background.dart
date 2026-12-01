import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/widgets/surge/surge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

const _customBackgroundKey = 'custom_background_props';
const _wallpaperPrefix = 'custom_wallpaper_';
const _unset = Object();
const _allowedImageExts = {'.png', '.jpg', '.jpeg', '.webp', '.bmp', '.gif'};

bool _safeFileExists(String? path) {
  if (path == null || path.isEmpty) {
    return false;
  }
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}

@immutable
class CustomBackgroundProps {
  const CustomBackgroundProps({
    this.enabled = false,
    this.imagePath,
    this.blur = 0.0,
    this.maskOpacity = 0.08,
    this.cardOpacity = 0.62,
    this.cardGlass = true,
  });

  static const defaultBlur = 0.0;
  static const defaultMaskOpacity = 0.08;
  static const defaultCardOpacity = 0.62;
  static const defaultCardGlass = true;

  final bool enabled;
  final String? imagePath;
  final double blur;
  final double maskOpacity;
  final double cardOpacity;
  final bool cardGlass;

  bool get hasImage => imagePath != null && imagePath!.isNotEmpty;

  bool get isActive => enabled && _safeFileExists(imagePath);

  bool get isDefaultStyle =>
      blur == defaultBlur &&
      maskOpacity == defaultMaskOpacity &&
      cardOpacity == defaultCardOpacity &&
      cardGlass == defaultCardGlass;

  CustomBackgroundProps copyWith({
    bool? enabled,
    Object? imagePath = _unset,
    double? blur,
    double? maskOpacity,
    double? cardOpacity,
    bool? cardGlass,
  }) {
    return CustomBackgroundProps(
      enabled: enabled ?? this.enabled,
      imagePath: identical(imagePath, _unset)
          ? this.imagePath
          : imagePath as String?,
      blur: blur ?? this.blur,
      maskOpacity: maskOpacity ?? this.maskOpacity,
      cardOpacity: cardOpacity ?? this.cardOpacity,
      cardGlass: cardGlass ?? this.cardGlass,
    );
  }

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'imagePath': imagePath,
    'blur': blur,
    'maskOpacity': maskOpacity,
    'cardOpacity': cardOpacity,
    'cardGlass': cardGlass,
  };

  factory CustomBackgroundProps.fromJson(Map<String, dynamic> json) {
    double readDouble(String key, double fallback, double min, double max) {
      final raw = json[key];
      if (raw is num && raw.isFinite) {
        return raw.toDouble().clamp(min, max).toDouble();
      }
      return fallback;
    }

    final rawPath = json['imagePath'];
    return CustomBackgroundProps(
      enabled: json['enabled'] == true,
      imagePath: rawPath is String && rawPath.isNotEmpty ? rawPath : null,
      blur: readDouble('blur', defaultBlur, 0.0, 25.0),
      maskOpacity: readDouble('maskOpacity', defaultMaskOpacity, 0.0, 0.85),
      cardOpacity: readDouble('cardOpacity', defaultCardOpacity, 0.25, 1.0),
      cardGlass: json['cardGlass'] is bool
          ? json['cardGlass'] as bool
          : defaultCardGlass,
    );
  }

  static Future<CustomBackgroundProps> loadFromPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_customBackgroundKey);
      if (raw == null || raw.isEmpty) {
        return const CustomBackgroundProps();
      }
      final decoded = json.decode(raw);
      if (decoded is Map<String, dynamic>) {
        return CustomBackgroundProps.fromJson(decoded);
      }
      if (decoded is Map) {
        return CustomBackgroundProps.fromJson(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
    } catch (e) {
      debugPrint('load custom background error: $e');
    }
    return const CustomBackgroundProps();
  }

  static Future<void> saveToPreferences(CustomBackgroundProps props) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_customBackgroundKey, json.encode(props.toJson()));
    } catch (e) {
      debugPrint('save custom background error: $e');
    }
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is CustomBackgroundProps &&
            other.enabled == enabled &&
            other.imagePath == imagePath &&
            other.blur == blur &&
            other.maskOpacity == maskOpacity &&
            other.cardOpacity == cardOpacity &&
            other.cardGlass == cardGlass;
  }

  @override
  int get hashCode => Object.hash(
    enabled,
    imagePath,
    blur,
    maskOpacity,
    cardOpacity,
    cardGlass,
  );
}

class CustomBackgroundNotifier extends Notifier<CustomBackgroundProps> {
  CustomBackgroundNotifier([this._initial = const CustomBackgroundProps()]);

  final CustomBackgroundProps _initial;

  @override
  CustomBackgroundProps build() => _initial;

  void update(
    CustomBackgroundProps Function(CustomBackgroundProps state) fn, {
    bool persist = true,
  }) {
    final next = fn(state);
    if (next == state) {
      return;
    }
    state = next;
    if (persist) {
      unawaited(CustomBackgroundProps.saveToPreferences(next));
    }
  }

  void persist() {
    unawaited(CustomBackgroundProps.saveToPreferences(state));
  }

  Future<bool> pickWallpaper() async {
    try {
      final xFile = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (xFile == null) {
        return false;
      }
      final rawExt = p.extension(xFile.name).toLowerCase();
      final ext = _allowedImageExts.contains(rawExt) ? rawExt : '.jpg';
      final bytes = await xFile.readAsBytes();
      if (bytes.isEmpty) {
        return false;
      }
      final homeDir = await appPath.homeDirPath;
      await _cleanupOldWallpapers(homeDir);
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final destPath = p.join(homeDir, '$_wallpaperPrefix$timestamp$ext');
      final destFile = File(destPath);
      await destFile.parent.create(recursive: true);
      await destFile.writeAsBytes(bytes, flush: true);
      update((s) => s.copyWith(enabled: true, imagePath: destPath));
      return true;
    } catch (e) {
      debugPrint('pick wallpaper error: $e');
      return false;
    }
  }

  Future<void> clearWallpaper() async {
    final oldPath = state.imagePath;
    update((s) => s.copyWith(enabled: false, imagePath: null));
    if (oldPath != null && oldPath.isNotEmpty) {
      try {
        final homeDir = await appPath.homeDirPath;
        if (p.isWithin(homeDir, oldPath)) {
          final file = File(oldPath);
          if (await file.exists()) {
            await file.delete();
          }
        }
      } catch (_) {}
    }
  }

  void resetStyle() {
    update(
      (s) => s.copyWith(
        blur: CustomBackgroundProps.defaultBlur,
        maskOpacity: CustomBackgroundProps.defaultMaskOpacity,
        cardOpacity: CustomBackgroundProps.defaultCardOpacity,
        cardGlass: CustomBackgroundProps.defaultCardGlass,
      ),
    );
  }

  Future<void> _cleanupOldWallpapers(String homeDir) async {
    try {
      final dir = Directory(homeDir);
      if (!await dir.exists()) {
        return;
      }
      await for (final entity in dir.list()) {
        if (entity is File &&
            p.basename(entity.path).startsWith(_wallpaperPrefix)) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }
}

final customBackgroundProvider =
    NotifierProvider<CustomBackgroundNotifier, CustomBackgroundProps>(
      CustomBackgroundNotifier.new,
    );

class CustomBackgroundScope extends InheritedWidget {
  const CustomBackgroundScope({
    super.key,
    required this.props,
    required super.child,
  });

  final CustomBackgroundProps props;

  static CustomBackgroundProps maybeOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<CustomBackgroundScope>()
            ?.props ??
        const CustomBackgroundProps();
  }

  @override
  bool updateShouldNotify(CustomBackgroundScope oldWidget) {
    return props != oldWidget.props;
  }
}

SurgeTheme applyCustomBackgroundToSurgeTheme(
  SurgeTheme surge,
  CustomBackgroundProps props,
  Brightness brightness,
) {
  if (!props.isActive) {
    return surge;
  }
  final alpha = props.cardOpacity.clamp(0.25, 1.0).toDouble();
  final isDark = brightness == Brightness.dark;
  final cardColor = isDark
      ? surge.card.withValues(alpha: alpha)
      : Color.lerp(Colors.white, surge.card, 0.2)!.withValues(alpha: alpha);
  final elevatedAlpha = math.max(alpha, 0.88);
  final elevatedCardColor = isDark
      ? surge.elevatedCard
      : Color.lerp(
          Colors.white,
          surge.elevatedCard,
          0.25,
        )!.withValues(alpha: elevatedAlpha);
  final navAlpha = (alpha + 0.08).clamp(0.35, 0.92).toDouble();
  final navBarColor = isDark
      ? surge.navBar.withValues(alpha: navAlpha)
      : Color.lerp(
          Colors.white,
          surge.navBar,
          0.2,
        )!.withValues(alpha: navAlpha);
  final fillColor = isDark
      ? surge.fill.withValues(alpha: (alpha * 0.72).clamp(0.16, 0.8))
      : Colors.white.withValues(alpha: (alpha * 0.65).clamp(0.18, 0.72));
  final borderColor = isDark
      ? Colors.white.withValues(alpha: 0.16)
      : Colors.white.withValues(alpha: 0.62);

  return surge.copyWith(
    background: Colors.transparent,
    card: cardColor,
    elevatedCard: elevatedCardColor,
    navBar: navBarColor,
    navBorder: borderColor,
    fill: fillColor,
    separator: borderColor,
    shadow: surge.shadow.withValues(alpha: isDark ? 0.26 : 0.10),
  );
}

Widget buildCustomBackgroundLayer({
  required CustomBackgroundProps props,
  required Brightness brightness,
}) {
  final imagePath = props.imagePath;
  if (!props.enabled || imagePath == null || imagePath.isEmpty) {
    return const SizedBox.shrink();
  }
  final baseColor = brightness == Brightness.dark ? Colors.black : Colors.white;
  Widget image = Image.file(
    File(imagePath),
    key: ValueKey(imagePath),
    fit: BoxFit.cover,
    width: double.infinity,
    height: double.infinity,
    filterQuality: FilterQuality.medium,
    gaplessPlayback: true,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );
  if (props.blur > 0.01) {
    image = ImageFiltered(
      imageFilter: ImageFilter.blur(
        sigmaX: props.blur,
        sigmaY: props.blur,
        tileMode: TileMode.clamp,
      ),
      child: image,
    );
  }
  final maskAlpha = props.maskOpacity.clamp(0.0, 0.85).toDouble();
  return RepaintBoundary(
    child: Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: baseColor),
        image,
        if (maskAlpha > 0.001)
          ColoredBox(color: baseColor.withValues(alpha: maskAlpha)),
      ],
    ),
  );
}

class CustomBackgroundSection extends ConsumerWidget {
  const CustomBackgroundSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isZh = Localizations.localeOf(context).languageCode.startsWith('zh');
    final props = ref.watch(customBackgroundProvider);
    final notifier = ref.read(customBackgroundProvider.notifier);
    final surge = SurgeTheme.of(context);
    final hasImage = props.isActive || props.hasImage;
    final showReset = !props.isDefaultStyle;

    return SurgeSection(
      title: isZh ? '自定义壁纸' : 'Custom Wallpaper',
      showDividers: true,
      actions: [
        if (showReset)
          IconButton(
            tooltip: isZh ? '重置壁纸样式' : 'Reset wallpaper style',
            onPressed: notifier.resetStyle,
            icon: Icon(SurgeIcons.replay, size: 18, color: surge.primary),
          ),
      ],
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  isZh ? '启用自定义壁纸' : 'Enable custom wallpaper',
                  style: context.typography.rowTitle.copyWith(
                    color: surge.textPrimary,
                  ),
                ),
              ),
              Switch(
                value: props.enabled,
                onChanged: (value) async {
                  if (value && !props.isActive) {
                    await notifier.pickWallpaper();
                  } else {
                    notifier.update((s) => s.copyWith(enabled: value));
                  }
                },
              ),
            ],
          ),
        ),
        InkWell(
          onTap: () => notifier.pickWallpaper(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                if (_safeFileExists(props.imagePath))
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.file(
                      File(props.imagePath!),
                      key: ValueKey('thumb_${props.imagePath}'),
                      width: 44,
                      height: 28,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        SurgeIcons.camera,
                        size: 20,
                        color: surge.primary,
                      ),
                    ),
                  )
                else
                  Icon(SurgeIcons.camera, size: 20, color: surge.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasImage
                            ? (isZh ? '更换相册壁纸' : 'Change wallpaper')
                            : (isZh ? '从相册选择壁纸' : 'Choose wallpaper'),
                        style: context.typography.rowTitle.copyWith(
                          color: surge.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        hasImage
                            ? p.basename(props.imagePath!)
                            : (isZh
                                  ? '建议选择浅色二次元或风景图，毛玻璃更通透'
                                  : 'Pick an image from your gallery'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.typography.supporting.copyWith(
                          color: surge.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  SurgeIcons.chevronRight,
                  size: 18,
                  color: surge.textSecondary,
                ),
              ],
            ),
          ),
        ),
        if (hasImage)
          InkWell(
            onTap: () => notifier.clearWallpaper(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Icon(SurgeIcons.delete, size: 20, color: surge.red),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isZh ? '清除壁纸' : 'Clear wallpaper',
                      style: context.typography.rowTitle.copyWith(
                        color: surge.red,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (props.enabled && hasImage)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                _SliderRow(
                  label: isZh ? '背景模糊度' : 'Background blur',
                  valueText: props.blur.round().toString(),
                  value: props.blur,
                  min: 0.0,
                  max: 25.0,
                  divisions: 25,
                  onChanged: (v) => notifier.update(
                    (s) => s.copyWith(blur: v),
                    persist: false,
                  ),
                  onChangeEnd: (_) => notifier.persist(),
                ),
                _SliderRow(
                  label: isZh ? '遮罩浓度' : 'Overlay tint',
                  valueText: '${(props.maskOpacity * 100).round()}%',
                  value: props.maskOpacity,
                  min: 0.0,
                  max: 0.85,
                  divisions: 17,
                  onChanged: (v) => notifier.update(
                    (s) => s.copyWith(maskOpacity: v),
                    persist: false,
                  ),
                  onChangeEnd: (_) => notifier.persist(),
                ),
                _SliderRow(
                  label: isZh ? '卡片不透明度' : 'Card opacity',
                  valueText: '${(props.cardOpacity * 100).round()}%',
                  value: props.cardOpacity,
                  min: 0.25,
                  max: 1.0,
                  divisions: 15,
                  onChanged: (v) => notifier.update(
                    (s) => s.copyWith(cardOpacity: v),
                    persist: false,
                  ),
                  onChangeEnd: (_) => notifier.persist(),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isZh ? '卡片与底栏毛玻璃' : 'Frosted glass cards',
                      style: context.typography.rowTitle.copyWith(
                        color: surge.textPrimary,
                      ),
                    ),
                    Switch(
                      value: props.cardGlass,
                      onChanged: (value) =>
                          notifier.update((s) => s.copyWith(cardGlass: value)),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final surge = SurgeTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 2,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: context.typography.rowTitle.copyWith(
                color: surge.textPrimary,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: surge.fill,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                valueText,
                style: context.typography.badgeLabel.copyWith(
                  color: surge.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          divisions: divisions,
          label: valueText,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ],
    );
  }
}
