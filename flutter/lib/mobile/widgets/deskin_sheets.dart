import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/svg.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/gold_theme.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart'
    show customImageQualityDialog;
import 'package:flutter_hbb/common/widgets/toolbar.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/mobile/orientation_helper.dart';
import 'package:flutter_hbb/models/chat_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/mobile/widgets/custom_scale_widget.dart';
import 'package:flutter_hbb/mobile/widgets/dialog.dart' as mobile_dialog;
import 'package:flutter_hbb/mobile/pages/remote_page.dart'
    show getResolutionMenu, getVirtualDisplayMenu;

const int kMobileFps30 = 30;
const int kMobileBitrateQuality30Fps = 65;
const int kMobileFps60 = 60;
const int kMobileBitrateQuality60Fps = 90;

int mobileOptimalQualityForFps(int fps) =>
    fps >= kMobileFps60 ? kMobileBitrateQuality60Fps : kMobileBitrateQuality30Fps;

/// Embeddable Display, Network Security & Quality panel used inside RemotePage's
/// in-stack popover (avoids ModalBottomSheet drag/dismiss glitches in landscape).
class GoldDisplayPanel extends StatefulWidget {
  final String id;
  final FFI ffi;
  final VoidCallback onClose;

  const GoldDisplayPanel({
    super.key,
    required this.id,
    required this.ffi,
    required this.onClose,
  });

  @override
  State<GoldDisplayPanel> createState() => _GoldDisplayPanelState();
}

class _GoldDisplayPanelState extends State<GoldDisplayPanel> {
  final ScrollController _scrollController = ScrollController();
  bool _loading = true;
  List<TRadioMenu<String>> _viewStyleRadios = const [];
  List<TRadioMenu<String>> _imageQualityRadios = const [];
  List<TRadioMenu<String>> _codecRadios = const [];
  List<TToggleMenu> _cursorToggles = const [];
  List<TToggleMenu> _displayToggles = const [];
  List<TToggleMenu> _privacyModeList = const [];
  bool _kbdMapSupported = false;
  bool _kbdTranslateSupported = false;
  bool _kbdLegacySupported = false;
  String _selectedKeyboardMode = kKeyLegacyMode;
  String _selectedViewStyle = '';
  String _selectedQuality = '';
  String _selectedCodec = '';
  String _selectedFps = '30';
  String _selectedRotationMode = kRotationModeAuto;
  List<bool> _cursorValues = const [];
  List<bool> _displayValues = const [];
  List<bool> _privacyValues = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loadOptions());
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    final ffi = widget.ffi;
    final id = widget.id;
    final pi = ffi.ffiModel.pi;
    final sessionId = ffi.sessionId;

    List<TRadioMenu<String>> viewStyleRadios = const [];
    List<TRadioMenu<String>> imageQualityRadios = const [];
    List<TRadioMenu<String>> codecRadios = const [];
    List<TToggleMenu> cursorToggles = const [];
    List<TToggleMenu> displayToggles = const [];
    List<TToggleMenu> privacyModeList = const [];
    bool kbdMapSupported = false;
    bool kbdTranslateSupported = false;
    bool kbdLegacySupported = false;
    String kbdCurrentMode = '';
    String? fpsOption;

    try {
      viewStyleRadios = await toolbarViewStyle(context, id, ffi);
    } catch (e) {
      debugPrint('GoldDisplayPanel viewStyle load error: $e');
    }
    if (!mounted) return;

    try {
      imageQualityRadios = await toolbarImageQuality(context, id, ffi);
    } catch (e) {
      debugPrint('GoldDisplayPanel imageQuality load error: $e');
    }
    if (!mounted) return;

    try {
      codecRadios = await toolbarCodec(context, id, ffi);
    } catch (e) {
      debugPrint('GoldDisplayPanel codec load error: $e');
    }
    if (!mounted) return;

    try {
      cursorToggles = await toolbarCursor(context, id, ffi);
    } catch (e) {
      debugPrint('GoldDisplayPanel cursor load error: $e');
    }
    if (!mounted) return;

    try {
      displayToggles = await toolbarDisplayToggle(context, id, ffi);
    } catch (e) {
      debugPrint('GoldDisplayPanel displayToggle load error: $e');
    }
    if (!mounted) return;

    try {
      kbdMapSupported = bind.sessionIsKeyboardModeSupported(
          sessionId: sessionId, mode: kKeyMapMode);
      kbdTranslateSupported = bind.sessionIsKeyboardModeSupported(
          sessionId: sessionId, mode: kKeyTranslateMode);
      kbdLegacySupported = bind.sessionIsKeyboardModeSupported(
          sessionId: sessionId, mode: kKeyLegacyMode);
      kbdCurrentMode =
          await bind.sessionGetKeyboardMode(sessionId: sessionId) ?? '';
    } catch (e) {
      debugPrint('GoldDisplayPanel keyboardMode load error: $e');
    }
    if (!mounted) return;

    try {
      fpsOption =
          await bind.sessionGetOption(sessionId: sessionId, arg: 'custom-fps');
    } catch (e) {
      debugPrint('GoldDisplayPanel custom-fps load error: $e');
    }
    if (!mounted) return;

    try {
      final privacyModeState = PrivacyModeState.find(id);
      if ((pi.features.privacyMode && ffi.ffiModel.keyboard) ||
          privacyModeState.isNotEmpty) {
        privacyModeList =
            toolbarPrivacyMode(privacyModeState, context, id, ffi);
      }
    } catch (e) {
      debugPrint('GoldDisplayPanel privacyMode load error: $e');
    }
    if (!mounted) return;

    final validViewStyles = viewStyleRadios.map((e) => e.value).toSet();
    String selectedViewStyle =
        viewStyleRadios.isNotEmpty ? viewStyleRadios[0].groupValue : '';
    if (!validViewStyles.contains(selectedViewStyle)) {
      final fallback = bind.mainGetUserDefaultOption(key: kOptionViewStyle);
      if (validViewStyles.contains(fallback)) {
        selectedViewStyle = fallback;
      } else if (validViewStyles.contains(kRemoteViewStyleAdaptive)) {
        selectedViewStyle = kRemoteViewStyleAdaptive;
      } else if (viewStyleRadios.isNotEmpty) {
        selectedViewStyle = viewStyleRadios.first.value;
      }
    }

    final validQualities = imageQualityRadios.map((e) => e.value).toSet();
    String selectedQuality =
        imageQualityRadios.isNotEmpty ? imageQualityRadios[0].groupValue : '';
    if (!validQualities.contains(selectedQuality)) {
      final fallback = bind.mainGetUserDefaultOption(key: kOptionImageQuality);
      if (validQualities.contains(fallback)) {
        selectedQuality = fallback;
      } else if (validQualities.contains(kRemoteImageQualityBalanced)) {
        selectedQuality = kRemoteImageQualityBalanced;
      } else if (imageQualityRadios.isNotEmpty) {
        selectedQuality = imageQualityRadios.first.value;
      }
    }

    final validCodecs = codecRadios.map((e) => e.value).toSet();
    String selectedCodec =
        codecRadios.isNotEmpty ? codecRadios[0].groupValue : '';
    if (!validCodecs.contains(selectedCodec)) {
      final fallback =
          bind.mainGetUserDefaultOption(key: kOptionCodecPreference);
      if (validCodecs.contains(fallback)) {
        selectedCodec = fallback;
      } else if (validCodecs.contains('auto')) {
        selectedCodec = 'auto';
      } else if (codecRadios.isNotEmpty) {
        selectedCodec = codecRadios.first.value;
      }
    }

    final supportedModes = <String>[
      if (kbdMapSupported) kKeyMapMode,
      if (kbdTranslateSupported) kKeyTranslateMode,
      if (kbdLegacySupported) kKeyLegacyMode,
    ];
    String selectedKeyboardMode = kbdCurrentMode;
    if (!supportedModes.contains(selectedKeyboardMode)) {
      selectedKeyboardMode =
          supportedModes.isNotEmpty ? supportedModes.first : kKeyLegacyMode;
    }

    final selectedFps = int.tryParse(fpsOption ?? '') == kMobileFps60
        ? '$kMobileFps60'
        : '$kMobileFps30';
    final selectedRotationMode = getMobileRotationMode();

    setState(() {
      _viewStyleRadios = viewStyleRadios;
      _imageQualityRadios = imageQualityRadios;
      _codecRadios = codecRadios;
      _cursorToggles = cursorToggles;
      _displayToggles = displayToggles;
      _privacyModeList = privacyModeList;
      _kbdMapSupported = kbdMapSupported;
      _kbdTranslateSupported = kbdTranslateSupported;
      _kbdLegacySupported = kbdLegacySupported;
      _selectedKeyboardMode = selectedKeyboardMode;
      _selectedViewStyle = selectedViewStyle;
      _selectedQuality = selectedQuality;
      _selectedCodec = selectedCodec;
      _selectedFps = selectedFps;
      _selectedRotationMode = selectedRotationMode;
      _cursorValues = cursorToggles.map((e) => e.value).toList();
      _displayValues = displayToggles.map((e) => e.value).toList();
      _privacyValues = privacyModeList.map((e) => e.value).toList();
      _loading = false;
    });
  }

  Widget _buildNetworkStatusCard(BuildContext ctx) {
    final ffi = widget.ffi;
    final id = widget.id;
    final fg = GoldTheme.ink(ctx);
    final muted = GoldTheme.muted(ctx);
    final accent = GoldTheme.accent(ctx);

    return GoldSectionCard(
      title: translate('Network & Security'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Obx(() {
              ConnectionType? ct;
              try {
                ct = ConnectionTypeState.find(id);
              } catch (_) {}
              final secure = ct != null && ct.isValid()
                  ? ct.secure.value == ConnectionType.strSecure
                  : ffi.ffiModel.secure;
              final direct = ct != null && ct.isValid()
                  ? ct.direct.value == ConnectionType.strDirect
                  : ffi.ffiModel.direct;
              final streamType = ct != null && ct.isValid()
                  ? ct.stream_type.value
                  : ffi.ffiModel.cachedPeerData.streamType;

              if (secure == null || direct == null) {
                return Row(
                  children: [
                    Icon(Icons.sync_rounded, size: 22, color: muted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        translate('Detecting connection type...'),
                        style: TextStyle(color: muted, fontSize: 13),
                      ),
                    ),
                  ],
                );
              }

              final iconName =
                  '${secure ? 'secure' : 'insecure'}${direct ? '' : '_relay'}';
              final statusText = getConnectionText(secure, direct, streamType);
              return Row(
                children: [
                  SvgPicture.asset(
                    'assets/$iconName.svg',
                    width: 28,
                    height: 28,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          statusText,
                          style: TextStyle(
                            color: fg,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          direct
                              ? 'P2P ${streamType.isEmpty ? "TCP" : streamType}'
                              : 'Relay ${streamType.isEmpty ? "TCP" : streamType}',
                          style: TextStyle(color: muted, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }),
            ChangeNotifierProvider.value(
              value: ffi.qualityMonitorModel,
              child: Consumer<QualityMonitorModel>(
                builder: (c, qm, _) {
                  final d = qm.data;
                  final delayStr = d.delay == null
                      ? '-'
                      : ((d.fps ?? '')
                              .replaceAll(' ', '')
                              .replaceAll('0', '')
                              .isEmpty
                          ? '0ms'
                          : '${d.delay}ms');
                  final items = <(String, String)>[
                    ('FPS', d.fps ?? '-'),
                    ('Delay', delayStr),
                    ('Speed', d.speed ?? '-'),
                    ('Codec', d.codecFormat ?? '-'),
                  ];
                  return Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: items.map((pair) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: GoldTheme.elevated(c),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: GoldTheme.border(c),
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${pair.$1} ',
                                style: TextStyle(
                                  color: muted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Text(
                                pair.$2,
                                style: TextStyle(
                                  color: pair.$1 == 'Delay' ? accent : fg,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ffi = widget.ffi;
    final id = widget.id;
    final pi = ffi.ffiModel.pi;
    final sessionId = ffi.sessionId;
    final accent = GoldTheme.accent(context);
    final fg = GoldTheme.ink(context);
    final muted = GoldTheme.muted(context);
    final privacyModeState = PrivacyModeState.find(id);

    final displayCount = pi.displays.length;
    final showMonitorGrid = displayCount > 1 &&
        pi.currentDisplay != kAllDisplayValue &&
        (privacyModeState.isEmpty ||
            allowDisplaySwitchInPrivacyMode(pi, privacyModeState.value));

    final resolution = getResolutionMenu(ffi, id);
    final virtualDisplay = getVirtualDisplayMenu(ffi, id);

    final keyboardModeWidgets = <Widget>[];
    if (ffi.ffiModel.keyboard) {
      final modes = <(String, String)>[
        if (_kbdMapSupported) (kKeyMapMode, translate('Map')),
        if (_kbdTranslateSupported) (kKeyTranslateMode, translate('Translate')),
        if (_kbdLegacySupported) (kKeyLegacyMode, translate('Legacy')),
      ];
      if (modes.isNotEmpty) {
        keyboardModeWidgets.add(Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                translate('Keyboard mode'),
                style: TextStyle(
                  color: fg,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: modes.map((entry) {
                  final selected = _selectedKeyboardMode == entry.$1;
                  return ChoiceChip(
                    label: Text(entry.$2),
                    selected: selected,
                    selectedColor: accent,
                    backgroundColor: GoldTheme.elevated(context),
                    labelStyle: TextStyle(
                      color: selected ? Colors.white : fg,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                    side: BorderSide(
                      color: selected ? accent : GoldTheme.border(context),
                    ),
                    onSelected: (v) async {
                      if (!v) return;
                      HapticFeedback.selectionClick();
                      setState(() => _selectedKeyboardMode = entry.$1);
                      await bind.sessionSetKeyboardMode(
                        sessionId: sessionId,
                        value: entry.$1,
                      );
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ));
      }
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x4D000000),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: GoldTheme.isDark(context) ? GoldTheme.darkBg : GoldTheme.lightBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: GoldTheme.border(context), width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GoldSheetHeader(
            title: translate('Display & Quality'),
            subtitle:
                '${pi.platform} - Display ${pi.currentDisplay + 1}/${pi.displays.length}',
            trailing: IconButton(
              constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
              tooltip: translate('Reset canvas'),
              icon: Icon(Icons.center_focus_strong_rounded,
                  color: accent, size: 20),
              onPressed: () => ffi.cursorModel.reset(),
            ),
            onClose: widget.onClose,
          ),
          const Divider(height: 1),
          Flexible(
            child: Scrollbar(
              controller: _scrollController,
              thumbVisibility:
                  MediaQuery.of(context).size.width >
                  MediaQuery.of(context).size.height,
              child: SingleChildScrollView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics()),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildNetworkStatusCard(context),
                  const SizedBox(height: 8),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        ),
                      ),
                    )
                  else ...[
                    if (showMonitorGrid) ...[
                      GoldSectionCard(
                        title: translate('Displays'),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: List.generate(displayCount, (i) {
                              final active = i == pi.currentDisplay;
                              return InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () {
                                  if (i == pi.currentDisplay) return;
                                  openMonitorInTheSameTab(i, ffi, pi);
                                  widget.onClose();
                                },
                                child: Container(
                                  width: 48,
                                  height: 40,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: active
                                        ? accent
                                        : GoldTheme.elevated(context),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: active
                                          ? accent
                                          : GoldTheme.border(context),
                                    ),
                                  ),
                                  child: Text(
                                    '${i + 1}',
                                    style: TextStyle(
                                      color: active ? Colors.white : fg,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (resolution != null || virtualDisplay != null) ...[
                      GoldSectionCard(
                        child: Column(
                          children: [
                            if (resolution != null)
                              ListTile(
                                dense: true,
                                leading: Icon(Icons.aspect_ratio_rounded,
                                    color: muted, size: 19),
                                title: Text(
                                  translate('Resolution'),
                                  style: TextStyle(color: fg, fontSize: 14),
                                ),
                                trailing: Icon(Icons.chevron_right_rounded,
                                    color: muted),
                                onTap: () {
                                  widget.onClose();
                                  resolution.onPressed?.call();
                                },
                              ),
                            if (virtualDisplay != null)
                              ListTile(
                                dense: true,
                                leading: Icon(Icons.desktop_windows_outlined,
                                    color: muted, size: 19),
                                title: Text(
                                  translate('Virtual display'),
                                  style: TextStyle(color: fg, fontSize: 14),
                                ),
                                trailing: Icon(Icons.chevron_right_rounded,
                                    color: muted),
                                onTap: () {
                                  widget.onClose();
                                  virtualDisplay.onPressed?.call();
                                },
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    GoldSectionCard(
                      title: translate('View & Zoom'),
                      child: Column(
                        children: [
                          for (final e in _viewStyleRadios)
                            _goldRadioTile(
                              ctx: context,
                              label: (e.child as Text).data ?? '',
                              selected: _selectedViewStyle == e.value,
                              onTap: e.onChanged == null
                                  ? null
                                  : () async {
                                      HapticFeedback.selectionClick();
                                      setState(
                                          () => _selectedViewStyle = e.value);
                                      await bind.sessionSetViewStyle(
                                        sessionId: sessionId,
                                        value: e.value,
                                      );
                                      ffi.canvasModel.updateViewStyle();
                                    },
                            ),
                          if (_selectedViewStyle == kRemoteViewStyleCustom)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                              child: MobileCustomScaleControls(ffi: ffi),
                            ),
                          const Divider(height: 1),
                          GoldSwitchRow(
                            title: translate('Lock canvas'),
                            icon: Icons.lock_outline_rounded,
                            value: ffi.canvasModel.locked,
                            onChanged: (v) {
                              HapticFeedback.selectionClick();
                              ffi.canvasModel.setLocked(v);
                              setState(() {});
                            },
                          ),
                          const Divider(height: 1),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  translate('Screen Rotation'),
                                  style: TextStyle(
                                    color: muted,
                                    fontSize: 12.0,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    for (final option in const [
                                      (kRotationModeAuto, 'Auto'),
                                      (kRotationModeSystem, 'System'),
                                      (kRotationModePortrait, 'Portrait'),
                                    ])
                                      ChoiceChip(
                                        label: Text(translate(option.$2)),
                                        selected:
                                            _selectedRotationMode == option.$1,
                                        selectedColor: accent,
                                        backgroundColor:
                                            GoldTheme.elevated(context),
                                        labelStyle: TextStyle(
                                          color: _selectedRotationMode ==
                                                  option.$1
                                              ? Colors.white
                                              : fg,
                                          fontSize: 12.0,
                                          fontWeight: FontWeight.w600,
                                        ),
                                        side: BorderSide(
                                          color: _selectedRotationMode ==
                                                  option.$1
                                              ? accent
                                              : GoldTheme.border(context),
                                        ),
                                        onSelected: (v) async {
                                          if (!v) return;
                                          HapticFeedback.selectionClick();
                                          setState(() => _selectedRotationMode =
                                              option.$1);
                                          await setMobileRotationMode(
                                              option.$1);
                                        },
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    GoldSectionCard(
                      title: translate('Video & Codec'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final e in _imageQualityRadios)
                            _goldRadioTile(
                              ctx: context,
                              label: (e.child as Text).data ?? '',
                              selected: _selectedQuality == e.value,
                              onTap: e.onChanged == null
                                  ? null
                                  : () async {
                                      HapticFeedback.selectionClick();
                                      if (e.value ==
                                          kRemoteImageQualityCustom) {
                                        widget.onClose();
                                        await bind.sessionSetImageQuality(
                                          sessionId: sessionId,
                                          value: e.value,
                                        );
                                        customImageQualityDialog(
                                            sessionId, id, ffi);
                                        return;
                                      }
                                      setState(() {
                                        _selectedQuality = e.value;
                                        _selectedFps = '$kMobileFps30';
                                      });
                                      await bind.sessionSetImageQuality(
                                        sessionId: sessionId,
                                        value: e.value,
                                      );
                                    },
                            ),
                          const Divider(height: 1),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  translate('Frame Rate (Thermal)'),
                                  style: TextStyle(
                                    color: muted,
                                    fontSize: 12.0,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  translate(
                                      'Auto-tuned bitrate (1.3x / 1.8x)'),
                                  style: TextStyle(
                                    color: muted,
                                    fontSize: 11.0,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    for (final option in const [
                                      ('30', '30 FPS (Cool)'),
                                      ('60', '60 FPS (Smooth)'),
                                    ])
                                      ChoiceChip(
                                        label: Text(option.$2),
                                        selected: _selectedFps == option.$1,
                                        selectedColor: accent,
                                        backgroundColor:
                                            GoldTheme.elevated(context),
                                        labelStyle: TextStyle(
                                          color: _selectedFps == option.$1
                                              ? Colors.white
                                              : fg,
                                          fontSize: 12.0,
                                          fontWeight: FontWeight.w600,
                                        ),
                                        side: BorderSide(
                                          color: _selectedFps == option.$1
                                              ? accent
                                              : GoldTheme.border(context),
                                        ),
                                        onSelected: (v) async {
                                          if (!v) return;
                                          HapticFeedback.selectionClick();
                                          final fps = int.parse(option.$1);
                                          final quality =
                                              mobileOptimalQualityForFps(fps);
                                          setState(() {
                                            _selectedFps = option.$1;
                                            _selectedQuality =
                                                kRemoteImageQualityCustom;
                                          });
                                          await bind
                                              .sessionSetCustomImageQuality(
                                            sessionId: sessionId,
                                            value: quality,
                                          );
                                          await bind.sessionSetCustomFps(
                                            sessionId: sessionId,
                                            fps: fps,
                                          );
                                        },
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (_codecRadios.isNotEmpty) ...[
                            const Divider(height: 1),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    translate('Codec'),
                                    style: TextStyle(
                                      color: muted,
                                      fontSize: 12.0,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: _codecRadios.map((e) {
                                      final selected =
                                          _selectedCodec == e.value;
                                      final enabled = e.onChanged != null;
                                      return ChoiceChip(
                                        label:
                                            Text((e.child as Text).data ?? ''),
                                        selected: selected,
                                        selectedColor: accent,
                                        backgroundColor:
                                            GoldTheme.elevated(context),
                                        labelStyle: TextStyle(
                                          color: !enabled
                                              ? muted
                                              : (selected ? Colors.white : fg),
                                          fontSize: 12.0,
                                          fontWeight: FontWeight.w600,
                                        ),
                                        side: BorderSide(
                                          color: selected
                                              ? accent
                                              : GoldTheme.border(context),
                                        ),
                                        onSelected: !enabled
                                            ? null
                                            : (_) async {
                                                HapticFeedback.selectionClick();
                                                setState(() =>
                                                    _selectedCodec = e.value);
                                                await bind.sessionPeerOption(
                                                  sessionId: sessionId,
                                                  name: kOptionCodecPreference,
                                                  value: e.value,
                                                );
                                                bind.sessionChangePreferCodec(
                                                  sessionId: sessionId,
                                                );
                                              },
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (keyboardModeWidgets.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      GoldSectionCard(
                        title: translate('Input & Keyboard'),
                        child: Column(children: keyboardModeWidgets),
                      ),
                    ],
                    if (_cursorToggles.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      GoldSectionCard(
                        title: translate('Cursor'),
                        child: Column(
                          children: _cursorToggles.asMap().entries.map((entry) {
                            final idx = entry.key;
                            final e = entry.value;
                            final title =
                                (e.child as Text).data ?? translate('Option');
                            return GoldSwitchRow(
                              title: title,
                              value: _cursorValues[idx],
                              onChanged: e.onChanged == null
                                  ? null
                                  : (v) async {
                                      HapticFeedback.selectionClick();
                                      setState(() => _cursorValues[idx] = v);
                                      e.onChanged!(v);
                                    },
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                    if (_displayToggles.isNotEmpty ||
                        _privacyModeList.length == 1) ...[
                      const SizedBox(height: 8),
                      GoldSectionCard(
                        title: translate('Session & Audio'),
                        child: Column(
                          children: [
                            ..._displayToggles.asMap().entries.map((entry) {
                              final idx = entry.key;
                              final e = entry.value;
                              final title = _toggleTitle(e);
                              return GoldSwitchRow(
                                title: title,
                                icon: _toggleIcon(title),
                                value: _displayValues[idx],
                                onChanged: e.onChanged == null
                                    ? null
                                    : (v) async {
                                        HapticFeedback.selectionClick();
                                        setState(() => _displayValues[idx] = v);
                                        e.onChanged!(v);
                                      },
                              );
                            }),
                            if (_privacyModeList.length == 1)
                              GoldSwitchRow(
                                title: translate('Privacy mode'),
                                icon: Icons.shield_outlined,
                                value: _privacyValues[0],
                                onChanged: _privacyModeList[0].onChanged == null
                                    ? null
                                    : (v) async {
                                        HapticFeedback.selectionClick();
                                        setState(() => _privacyValues[0] = v);
                                        _privacyModeList[0].onChanged!(v);
                                      },
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (_privacyModeList.length > 1) ...[
                      const SizedBox(height: 8),
                      GoldSectionCard(
                        child: ListTile(
                          dense: true,
                          leading: Icon(Icons.shield_outlined,
                              color: muted, size: 20),
                          title: Text(
                            translate('Privacy mode'),
                            style: TextStyle(color: fg, fontSize: 14.5),
                          ),
                          trailing:
                              Icon(Icons.chevron_right_rounded, color: muted),
                          onTap: () {
                            widget.onClose();
                            mobile_dialog.setPrivacyModeDialog(
                                ffi.dialogManager,
                                _privacyModeList,
                                privacyModeState);
                          },
                        ),
                      ),
                    ],
                  ],
                ],
              ),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

/// Embeddable Actions panel adapted for both portrait and landscape mobile screens.
class GoldActionsPanel extends StatefulWidget {
  final String id;
  final FFI ffi;
  final String? password;
  final bool? isSharedPassword;
  final bool? forceRelay;
  final VoidCallback onClose;
  final VoidCallback onOpenChat;
  final VoidCallback onOpenVoiceCall;

  const GoldActionsPanel({
    super.key,
    required this.id,
    required this.ffi,
    this.password,
    this.isSharedPassword,
    this.forceRelay,
    required this.onClose,
    required this.onOpenChat,
    required this.onOpenVoiceCall,
  });

  @override
  State<GoldActionsPanel> createState() => _GoldActionsPanelState();
}

class _GoldActionsPanelState extends State<GoldActionsPanel> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _confirmAndOpenFileTransfer() async {
    final id = widget.id;
    final sessionId = widget.ffi.sessionId;
    final loginMethod = bind.sessionGetCommonSync(
            sessionId: sessionId, key: 'login_method', param: '') ??
        '';
    final connToken = bind.sessionGetConnToken(sessionId: sessionId);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(translate('Transfer file')),
        content: Text(translate(
            'Opening File Transfer on mobile will close the active desktop view. Continue?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(translate('Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(translate('OK')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    widget.onClose();
    final nav = Navigator.of(context);
    unawaited(bind.sessionClose(sessionId: sessionId));
    nav.pop();
    connect(
      nav.context,
      id,
      loginMethod: loginMethod,
      password: widget.password,
      isSharedPassword: widget.isSharedPassword,
      forceRelay: widget.forceRelay ?? false,
      isFileTransfer: true,
      connToken: connToken,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ffi = widget.ffi;
    final id = widget.id;
    final pi = ffi.ffiModel.pi;
    final sessionId = ffi.sessionId;
    final perms = ffi.ffiModel.permissions;
    final isDefaultConn = ffi.connType == ConnType.defaultConn;
    final isWaylandPeer = pi.platform == kPeerPlatformLinux && pi.isWayland;
    final hostContext = context;
    final menus = toolbarControls(context, id, ffi);
    final muted = GoldTheme.muted(context);
    final accent = GoldTheme.accent(context);
    final size = MediaQuery.of(context).size;
    final isLandscape = size.width > size.height;

    final tiles = <Widget>[
      GoldActionTile(
        icon: Icons.chat_bubble_outline_rounded,
        label: translate('Chat'),
        showBadge: ffi.chatModel.mobileUnreadSum.value > 0,
        onTap: () {
          widget.onClose();
          widget.onOpenChat();
        },
      ),
      GoldActionTile(
        icon: Icons.phone_in_talk_outlined,
        label: translate('Voice call'),
        active: ffi.chatModel.voiceCallStatus.value == VoiceCallStatus.connected,
        onTap: () {
          widget.onClose();
          widget.onOpenVoiceCall();
        },
      ),
      if (isDefaultConn)
        GoldActionTile(
          icon: Icons.folder_open_rounded,
          label: translate('Transfer file'),
          onTap: () => unawaited(_confirmAndOpenFileTransfer()),
        ),
      if (isDefaultConn)
        GoldActionTile(
          icon: Icons.terminal_rounded,
          label: translate('Terminal'),
          onTap: () {
            final connToken = bind.sessionGetConnToken(sessionId: sessionId);
            final loginMethod = bind.sessionGetCommonSync(
                    sessionId: sessionId, key: 'login_method', param: '') ??
                '';
            widget.onClose();
            connect(
              hostContext,
              id,
              loginMethod: loginMethod,
              password: widget.password,
              isSharedPassword: widget.isSharedPassword,
              forceRelay: widget.forceRelay ?? false,
              isTerminal: true,
              connToken: connToken,
            );
          },
        ),
      GoldActionTile(
        icon: Icons.screen_rotation_rounded,
        label: translate('Refresh'),
        onTap: () {
          sessionRefreshVideo(sessionId, pi);
          widget.onClose();
        },
      ),
      GoldActionTile(
        icon: Icons.crop_free_rounded,
        label: translate('Reset canvas'),
        onTap: () {
          ffi.cursorModel.reset();
          widget.onClose();
        },
      ),
      if (isDefaultConn &&
          pi.platform != kPeerPlatformAndroid &&
          perms['keyboard'] != false)
        GoldActionTile(
          icon: Icons.content_paste_rounded,
          label: translate('Send clipboard'),
          onTap: () async {
            widget.onClose();
            final data = await Clipboard.getData(Clipboard.kTextPlain);
            if (data?.text != null && data!.text!.isNotEmpty) {
              bind.sessionInputString(
                  sessionId: sessionId, value: data.text!);
            }
          },
        ),
      if (isDefaultConn && !ffi.ffiModel.viewOnly && ffi.ffiModel.keyboard)
        GoldActionTile(
          icon: Icons.lock_rounded,
          label: translate('Lock screen'),
          onTap: () {
            bind.sessionLockScreen(sessionId: sessionId);
            widget.onClose();
          },
        ),
      if (isDefaultConn &&
          !ffi.ffiModel.viewOnly &&
          ffi.ffiModel.keyboard &&
          (pi.platform == kPeerPlatformLinux || pi.sasEnabled))
        GoldActionTile(
          icon: Icons.keyboard_command_key_rounded,
          label: 'Ctrl+Alt+Del',
          onTap: () {
            bind.sessionCtrlAltDel(sessionId: sessionId);
            widget.onClose();
          },
        ),
      GoldActionTile(
        icon: Icons.fiber_manual_record_rounded,
        label: ffi.recordingModel.start
            ? translate('Stop recording')
            : translate('Record'),
        active: ffi.recordingModel.start,
        destructive: ffi.recordingModel.start,
        onTap: () {
          ffi.recordingModel.toggle();
          setState(() {});
        },
      ),
      if (ffi.ffiModel.isPeerAndroid)
        GoldActionTile(
          icon: Icons.android_rounded,
          label: translate('Android controls'),
          onTap: () {
            widget.onClose();
            ffi.dialogManager.toggleMobileActionsOverlay(ffi: ffi);
          },
        ),
      if (pi.platform == kPeerPlatformAndroid &&
          ffi.ffiModel.keyboard &&
          versionCmp(pi.version, '1.2.7') >= 0) ...[
        GoldActionTile(
          icon: Icons.arrow_back_rounded,
          label: translate('Back'),
          onTap: () {
            ffi.inputModel.onMobileBack();
            widget.onClose();
          },
        ),
        GoldActionTile(
          icon: Icons.home_outlined,
          label: translate('Home'),
          onTap: () {
            ffi.inputModel.onMobileHome();
            widget.onClose();
          },
        ),
        GoldActionTile(
          icon: Icons.apps_rounded,
          label: translate('Apps'),
          onTap: () {
            ffi.inputModel.onMobileApps();
            widget.onClose();
          },
        ),
        GoldActionTile(
          icon: Icons.volume_up_rounded,
          label: translate('Volume up'),
          onTap: () => ffi.inputModel.onMobileVolumeUp(),
        ),
        GoldActionTile(
          icon: Icons.volume_down_rounded,
          label: translate('Volume down'),
          onTap: () => ffi.inputModel.onMobileVolumeDown(),
        ),
        GoldActionTile(
          icon: Icons.power_settings_new_rounded,
          label: translate('Power'),
          destructive: true,
          onTap: () {
            ffi.inputModel.onMobilePower();
            widget.onClose();
          },
        ),
      ],
    ];

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x4D000000),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: GoldTheme.isDark(context) ? GoldTheme.darkBg : GoldTheme.lightBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: GoldTheme.border(context), width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GoldSheetHeader(
            title: translate('Actions'),
            subtitle: pi.platform,
            onClose: widget.onClose,
          ),
          const Divider(height: 1),
          Flexible(
            child: Scrollbar(
              controller: _scrollController,
              thumbVisibility: isLandscape,
              child: SingleChildScrollView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics()),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GridView.count(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: isLandscape ? 6 : 4,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: isLandscape ? 1.25 : 1.0,
                    children: tiles,
                  ),
                  if (menus.any((m) => m.onPressed != null)) ...[
                    const SizedBox(height: 12),
                    GoldSectionCard(
                      title: translate('System & Security'),
                      child: Column(
                        children: menus
                            .where((m) => !m.divider && m.onPressed != null)
                            .map((m) {
                          final label = _extractMenuLabel(m.child);
                          final isOsPassword =
                              label == translate('OS Password');
                          return ListTile(
                            dense: true,
                            leading: Icon(
                              _menuIcon(label),
                              size: 19,
                              color: accent,
                            ),
                            title: m.child,
                            trailing: isOsPassword
                                ? IconButton(
                                    icon: Icon(Icons.edit, color: accent),
                                    onPressed: () {
                                      widget.onClose();
                                      handleOsPasswordEditIcon(
                                        sessionId,
                                        ffi.dialogManager,
                                      );
                                    },
                                  )
                                : (m.trailingIcon ??
                                    Icon(Icons.chevron_right_rounded,
                                        color: muted, size: 20)),
                            onTap: () {
                              widget.onClose();
                              m.onPressed!.call();
                            },
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                  if (isWaylandPeer) ...[
                    const SizedBox(height: 8),
                    Text(
                      translate('wayland-keyboard-input-reset-choice-tip'),
                      style: TextStyle(color: muted, fontSize: 11.5),
                    ),
                  ],
                ],
              ),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

/// Thin dialog wrapper for callers outside RemotePage's popover stack.
Future<void> showGoldDisplaySheet(
  BuildContext context,
  String id,
  FFI ffi,
) async {
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black38,
    builder: (ctx) => Center(
      child: Material(
        color: Colors.transparent,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 420,
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: GoldDisplayPanel(
              id: id,
              ffi: ffi,
              onClose: () => Navigator.of(ctx).pop(),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Thin dialog wrapper for callers outside RemotePage's popover stack.
Future<void> showGoldActionsSheet(
  BuildContext context,
  String id,
  FFI ffi, {
  String? password,
  bool? isSharedPassword,
  bool? forceRelay,
  required VoidCallback onOpenChat,
  required VoidCallback onOpenVoiceCall,
}) async {
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black38,
    builder: (ctx) {
      final size = MediaQuery.of(ctx).size;
      final isLandscape = size.width > size.height;
      return Center(
        child: Material(
          color: Colors.transparent,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: isLandscape ? 540 : 390,
              maxHeight: size.height * 0.85,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: GoldActionsPanel(
                id: id,
                ffi: ffi,
                password: password,
                isSharedPassword: isSharedPassword,
                forceRelay: forceRelay,
                onClose: () => Navigator.of(ctx).pop(),
                onOpenChat: onOpenChat,
                onOpenVoiceCall: onOpenVoiceCall,
              ),
            ),
          ),
        ),
      );
    },
  );
}

String _toggleTitle(TToggleMenu e) {
  final child = e.child;
  if (child is Text) return translate(child.data ?? '');
  if (child is Row) {
    for (final c in child.children) {
      if (c is Text) return translate(c.data ?? '');
    }
  }
  return translate('Option');
}

IconData _toggleIcon(String label) {
  final l = label.toLowerCase();
  if (l.contains('quality')) return Icons.speed_rounded;
  if (l.contains('mute')) return Icons.volume_off_outlined;
  if (l.contains('clipboard')) return Icons.content_paste_off_outlined;
  if (l.contains('file copy')) return Icons.folder_copy_outlined;
  if (l.contains('swap') || l.contains('control')) return Icons.swap_horiz_rounded;
  if (l.contains('wheel')) return Icons.mouse_outlined;
  if (l.contains('color')) return Icons.palette_outlined;
  if (l.contains('view mode')) return Icons.visibility_off_outlined;
  if (l.contains('lock after')) return Icons.lock_clock_outlined;
  return Icons.tune_rounded;
}

Widget _goldRadioTile({
  required BuildContext ctx,
  required String label,
  required bool selected,
  required VoidCallback? onTap,
}) {
  final fg = GoldTheme.ink(ctx);
  final muted = GoldTheme.muted(ctx);
  final accent = GoldTheme.accent(ctx);
  return InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected
                    ? accent
                    : (onTap == null
                        ? muted.withOpacity(0.4)
                        : const Color(0xFF9CA3AF)),
                width: selected ? 2.0 : 1.5,
              ),
            ),
            alignment: Alignment.center,
            child: selected
                ? Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent,
                    ),
                  )
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: onTap == null ? muted : fg,
                fontSize: 14.0,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

String _extractMenuLabel(Widget child) {
  if (child is Text) return translate(child.data ?? '');
  if (child is Obx) {
    return translate('Block user input');
  }
  if (child is Row) {
    for (final c in child.children) {
      if (c is Text) return translate(c.data ?? '');
    }
  }
  return translate('Action');
}

IconData _menuIcon(String label) {
  final l = label.toLowerCase();
  if (l.contains('restart')) return Icons.restart_alt_rounded;
  if (l.contains('password')) return Icons.password_rounded;
  if (l.contains('elevation')) return Icons.admin_panel_settings_outlined;
  if (l.contains('clipboard')) return Icons.content_paste_rounded;
  if (l.contains('fingerprint')) return Icons.fingerprint_rounded;
  if (l.contains('block')) return Icons.block_rounded;
  if (l.contains('note')) return Icons.sticky_note_2_outlined;
  return Icons.settings_outlined;
}
