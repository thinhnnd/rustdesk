import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/gold_theme.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/toolbar.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/chat_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/mobile/widgets/custom_scale_widget.dart';
import 'package:flutter_hbb/mobile/widgets/dialog.dart' as mobile_dialog;
import 'package:flutter_hbb/mobile/pages/remote_page.dart'
    show getResolutionMenu, getVirtualDisplayMenu;

/// Shows the RustDesk Gold Display & Quality bottom sheet with full original
/// RustDesk options: Multi-Monitor, Resolution/Virtual Display, View & Zoom,
/// Image Quality, Codec, Keyboard Mode, Cursor, Display, Input & Audio toggles.
Future<void> showGoldDisplaySheet(
  BuildContext context,
  String id,
  FFI ffi,
) async {
  final pi = ffi.ffiModel.pi;
  final sessionId = ffi.sessionId;

  // Preload session radio/toggle descriptors outside the modal so UI stays snappy.
  final viewStyleRadios = await toolbarViewStyle(context, id, ffi);
  final imageQualityRadios = await toolbarImageQuality(context, id, ffi);
  final codecRadios = await toolbarCodec(context, id, ffi);
  final cursorToggles = await toolbarCursor(context, id, ffi);
  final displayToggles = await toolbarDisplayToggle(context, id, ffi);

  final kbdMapSupported =
      bind.sessionIsKeyboardModeSupported(sessionId: sessionId, mode: kKeyMapMode);
  final kbdTranslateSupported = bind.sessionIsKeyboardModeSupported(
      sessionId: sessionId, mode: kKeyTranslateMode);
  final kbdLegacySupported = bind.sessionIsKeyboardModeSupported(
      sessionId: sessionId, mode: kKeyLegacyMode);
  final kbdCurrentMode =
      await bind.sessionGetKeyboardMode(sessionId: sessionId) ?? kKeyLegacyMode;

  final privacyModeState = PrivacyModeState.find(id);
  List<TToggleMenu> privacyModeList = [];
  if ((pi.features.privacyMode && ffi.ffiModel.keyboard) ||
      privacyModeState.isNotEmpty) {
    privacyModeList = toolbarPrivacyMode(privacyModeState, context, id, ffi);
  }

  if (!context.mounted) return;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) {
      var selectedViewStyle =
          viewStyleRadios.isNotEmpty ? viewStyleRadios[0].groupValue : '';
      var selectedQuality =
          imageQualityRadios.isNotEmpty
              ? imageQualityRadios[0].groupValue
              : '';
      var selectedCodec =
          codecRadios.isNotEmpty ? codecRadios[0].groupValue : '';
      var selectedKeyboardMode = kbdCurrentMode;

      final cursorValues = cursorToggles.map((e) => e.value).toList();
      final displayValues = displayToggles.map((e) => e.value).toList();
      final privacyValues = privacyModeList.map((e) => e.value).toList();

      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final accent = GoldTheme.accent(ctx);
          final fg = GoldTheme.ink(ctx);
          final muted = GoldTheme.muted(ctx);
          final maxH = MediaQuery.of(ctx).size.height * 0.84;

          final displayCount = pi.displays.length;
          final showMonitorGrid = displayCount > 1 &&
              pi.currentDisplay != kAllDisplayValue &&
              (privacyModeState.isEmpty ||
                  allowDisplaySwitchInPrivacyMode(pi, privacyModeState.value));

          final resolution = getResolutionMenu(ffi, id);
          final virtualDisplay = getVirtualDisplayMenu(ffi, id);

          // Build optional Keyboard Mode selector widgets.
          final keyboardModeWidgets = <Widget>[];
          if (ffi.ffiModel.keyboard) {
            final modes = <(String, String)>[
              if (kbdMapSupported) (kKeyMapMode, translate('Map')),
              if (kbdTranslateSupported) (kKeyTranslateMode, translate('Translate')),
              if (kbdLegacySupported) (kKeyLegacyMode, translate('Legacy')),
            ];
            if (modes.isNotEmpty) {
              keyboardModeWidgets.add(const Divider(height: 1));
              keyboardModeWidgets.add(Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      translate('Keyboard mode'),
                      style: TextStyle(
                        color: fg,
                        fontSize: 14.0,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: modes.map((entry) {
                        final selected = selectedKeyboardMode == entry.$1;
                        return ChoiceChip(
                          label: Text(entry.$2),
                          selected: selected,
                          selectedColor: accent,
                          backgroundColor: GoldTheme.elevated(ctx),
                          labelStyle: TextStyle(
                            color: selected ? Colors.white : fg,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                          side: BorderSide(
                            color: selected
                                ? accent
                                : GoldTheme.border(ctx),
                          ),
                          onSelected: (v) async {
                            if (!v) return;
                            setSheetState(() => selectedKeyboardMode = entry.$1);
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

          return SafeArea(
            top: false,
            child: Container(
              constraints: BoxConstraints(maxHeight: maxH),
              decoration: BoxDecoration(
                color: GoldTheme.isDark(ctx) ? GoldTheme.darkBg : GoldTheme.lightBg,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x66000000),
                    blurRadius: 24,
                    offset: Offset(0, -4),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 10),
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: muted.withOpacity(0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  GoldSheetHeader(
                    title: translate('Display & Quality'),
                    subtitle:
                        '${pi.platform} - Display ${pi.currentDisplay + 1}/${pi.displays.length}',
                    trailing: IconButton(
                      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                      tooltip: translate('Reset canvas'),
                      icon: Icon(Icons.center_focus_strong_rounded,
                          color: accent, size: 21),
                      onPressed: () {
                        ffi.cursorModel.reset();
                      },
                    ),
                    onClose: () => Navigator.of(ctx).pop(),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Multi-monitor switcher & display actions
                          if (showMonitorGrid) ...[
                            GoldSectionCard(
                              title: translate('Displays'),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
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
                                        Navigator.of(ctx).pop();
                                      },
                                      child: Container(
                                        width: 52,
                                        height: 44,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: active
                                              ? accent
                                              : GoldTheme.elevated(ctx),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(
                                            color: active
                                                ? accent
                                                : GoldTheme.border(ctx),
                                          ),
                                        ),
                                        child: Text(
                                          '${i + 1}',
                                          style: TextStyle(
                                            color: active ? Colors.white : fg,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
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
                                          color: muted, size: 20),
                                      title: Text(
                                        translate('Resolution'),
                                        style: TextStyle(color: fg, fontSize: 14),
                                      ),
                                      trailing: Icon(Icons.chevron_right_rounded,
                                          color: muted),
                                      onTap: () {
                                        Navigator.of(ctx).pop();
                                        resolution.onPressed?.call();
                                      },
                                    ),
                                  if (virtualDisplay != null)
                                    ListTile(
                                      dense: true,
                                      leading: Icon(Icons.desktop_windows_outlined,
                                          color: muted, size: 20),
                                      title: Text(
                                        translate('Virtual display'),
                                        style: TextStyle(color: fg, fontSize: 14),
                                      ),
                                      trailing: Icon(Icons.chevron_right_rounded,
                                          color: muted),
                                      onTap: () {
                                        Navigator.of(ctx).pop();
                                        virtualDisplay.onPressed?.call();
                                      },
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],

                          // View & Zoom section
                          GoldSectionCard(
                            title: translate('View & Zoom'),
                            child: Column(
                              children: [
                                for (final e in viewStyleRadios)
                                  _goldRadioTile(
                                    ctx: ctx,
                                    label: (e.child as Text).data ?? '',
                                    selected: selectedViewStyle == e.value,
                                    onTap: e.onChanged == null
                                        ? null
                                        : () {
                                            e.onChanged!(e.value);
                                            setSheetState(
                                              () => selectedViewStyle = e.value,
                                            );
                                          },
                                  ),
                                if (selectedViewStyle == kRemoteViewStyleCustom)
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
                                    ffi.canvasModel.setLocked(v);
                                    setSheetState(() {});
                                  },
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),

                          // Quality & Codec section
                          if (imageQualityRadios.isNotEmpty || codecRadios.isNotEmpty)
                            GoldSectionCard(
                              title: translate('Video & Codec'),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (imageQualityRadios.isNotEmpty) ...[
                                    for (final e in imageQualityRadios)
                                      _goldRadioTile(
                                        ctx: ctx,
                                        label: (e.child as Text).data ?? '',
                                        selected: selectedQuality == e.value,
                                        onTap: e.onChanged == null
                                            ? null
                                            : () {
                                                e.onChanged!(e.value);
                                                setSheetState(() =>
                                                    selectedQuality = e.value);
                                              },
                                      ),
                                  ],
                                  if (codecRadios.isNotEmpty) ...[
                                    const Divider(height: 1),
                                    Padding(
                                      padding:
                                          const EdgeInsets.fromLTRB(14, 10, 14, 8),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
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
                                            children: codecRadios.map((e) {
                                              final selected =
                                                  selectedCodec == e.value;
                                              final enabled = e.onChanged != null;
                                              return ChoiceChip(
                                                label: Text(
                                                    (e.child as Text).data ?? ''),
                                                selected: selected,
                                                selectedColor: accent,
                                                backgroundColor:
                                                    GoldTheme.elevated(ctx),
                                                labelStyle: TextStyle(
                                                  color: !enabled
                                                      ? muted
                                                      : (selected
                                                          ? Colors.white
                                                          : fg),
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                                side: BorderSide(
                                                  color: selected
                                                      ? accent
                                                      : GoldTheme.border(ctx),
                                                ),
                                                onSelected: !enabled
                                                    ? null
                                                    : (_) {
                                                        e.onChanged!(e.value);
                                                        setSheetState(() =>
                                                            selectedCodec =
                                                                e.value);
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

                          // Input & Keyboard section
                          if (keyboardModeWidgets.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            GoldSectionCard(
                              title: translate('Input & Keyboard'),
                              child: Column(children: keyboardModeWidgets),
                            ),
                          ],

                          // Cursor & Privacy toggles
                          if (cursorToggles.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            GoldSectionCard(
                              title: translate('Cursor'),
                              child: Column(
                                children:
                                    cursorToggles.asMap().entries.map((entry) {
                                  final idx = entry.key;
                                  final e = entry.value;
                                  final title =
                                      (e.child as Text).data ?? translate('Option');
                                  return GoldSwitchRow(
                                    title: title,
                                    value: cursorValues[idx],
                                    onChanged: e.onChanged == null
                                        ? null
                                        : (v) {
                                            e.onChanged!(v);
                                            setSheetState(
                                                () => cursorValues[idx] = v);
                                          },
                                  );
                                }).toList(),
                              ),
                            ),
                          ],

                          // Display, Audio, Clipboard & Session toggles
                          if (displayToggles.isNotEmpty || privacyModeList.length == 1) ...[
                            const SizedBox(height: 8),
                            GoldSectionCard(
                              title: translate('Session & Audio'),
                              child: Column(
                                children: [
                                  ...displayToggles.asMap().entries.map((entry) {
                                    final idx = entry.key;
                                    final e = entry.value;
                                    final title = _toggleTitle(e);
                                    return GoldSwitchRow(
                                      title: title,
                                      icon: _toggleIcon(title),
                                      value: displayValues[idx],
                                      onChanged: e.onChanged == null
                                          ? null
                                          : (v) {
                                              e.onChanged!(v);
                                              setSheetState(
                                                  () => displayValues[idx] = v);
                                            },
                                    );
                                  }),
                                  if (privacyModeList.length == 1)
                                    GoldSwitchRow(
                                      title: translate('Privacy mode'),
                                      icon: Icons.shield_outlined,
                                      value: privacyValues[0],
                                      onChanged: privacyModeList[0].onChanged == null
                                          ? null
                                          : (v) {
                                              privacyModeList[0].onChanged!(v);
                                              setSheetState(
                                                  () => privacyValues[0] = v);
                                            },
                                    ),
                                ],
                              ),
                            ),
                          ],

                          if (privacyModeList.length > 1) ...[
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
                                trailing: Icon(Icons.chevron_right_rounded,
                                    color: muted),
                                onTap: () {
                                  Navigator.of(ctx).pop();
                                  mobile_dialog.setPrivacyModeDialog(
                                      ffi.dialogManager,
                                      privacyModeList,
                                      privacyModeState);
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? accent : (onTap == null ? muted.withOpacity(0.4) : const Color(0xFF9CA3AF)),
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
                fontSize: 14.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Shows the RustDesk Gold Actions bottom sheet: thumb-reachable grid restoring
/// Chat, Voice Call, Transfer File, Terminal, Android Controls, Recording,
/// Clipboard, Session Lock, plus System & Security commands.
Future<void> showGoldActionsSheet(
  BuildContext context,
  String id,
  FFI ffi, {
  required VoidCallback onOpenChat,
  required VoidCallback onOpenVoiceCall,
}) async {
  final pi = ffi.ffiModel.pi;
  final sessionId = ffi.sessionId;
  final perms = ffi.ffiModel.permissions;
  final isDefaultConn = ffi.connType == ConnType.defaultConn;
  final isWaylandPeer = pi.platform == kPeerPlatformLinux && pi.isWayland;
  final menus = toolbarControls(context, id, ffi);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final muted = GoldTheme.muted(ctx);
          final accent = GoldTheme.accent(ctx);
          final maxH = MediaQuery.of(ctx).size.height * 0.82;

          final tiles = <Widget>[
            GoldActionTile(
              icon: Icons.chat_bubble_outline_rounded,
              label: translate('Chat'),
              showBadge: ffi.chatModel.mobileUnreadSum.value > 0,
              onTap: () {
                Navigator.of(ctx).pop();
                onOpenChat();
              },
            ),
            GoldActionTile(
              icon: Icons.phone_in_talk_outlined,
              label: translate('Voice call'),
              active: ffi.chatModel.voiceCallStatus.value ==
                  VoiceCallStatus.connected,
              onTap: () {
                Navigator.of(ctx).pop();
                onOpenVoiceCall();
              },
            ),
            if (isDefaultConn)
              GoldActionTile(
                icon: Icons.folder_open_rounded,
                label: translate('Transfer file'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  final connToken = bind.sessionGetConnToken(sessionId: sessionId);
                  connect(context, id,
                      loginMethod: bind.sessionGetCommonSync(
                              sessionId: sessionId,
                              key: 'login_method',
                              param: '') ??
                          '',
                      isFileTransfer: true,
                      connToken: connToken);
                },
              ),
            if (isDefaultConn)
              GoldActionTile(
                icon: Icons.terminal_rounded,
                label: translate('Terminal'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  final connToken = bind.sessionGetConnToken(sessionId: sessionId);
                  connect(context, id,
                      loginMethod: bind.sessionGetCommonSync(
                              sessionId: sessionId,
                              key: 'login_method',
                              param: '') ??
                          '',
                      isTerminal: true,
                      connToken: connToken);
                },
              ),
            GoldActionTile(
              icon: Icons.screen_rotation_rounded,
              label: translate('Refresh'),
              onTap: () {
                sessionRefreshVideo(sessionId, pi);
                Navigator.of(ctx).pop();
              },
            ),
            GoldActionTile(
              icon: Icons.crop_free_rounded,
              label: translate('Reset canvas'),
              onTap: () {
                ffi.cursorModel.reset();
                Navigator.of(ctx).pop();
              },
            ),
            if (isDefaultConn &&
                pi.platform != kPeerPlatformAndroid &&
                perms['keyboard'] != false)
              GoldActionTile(
                icon: Icons.content_paste_rounded,
                label: translate('Send clipboard'),
                onTap: () async {
                  Navigator.of(ctx).pop();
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
                  Navigator.of(ctx).pop();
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
                  Navigator.of(ctx).pop();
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
                setSheetState(() {});
              },
            ),
            if (ffi.ffiModel.isPeerAndroid)
              GoldActionTile(
                icon: Icons.android_rounded,
                label: translate('Android controls'),
                onTap: () {
                  Navigator.of(ctx).pop();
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
                  Navigator.of(ctx).pop();
                },
              ),
              GoldActionTile(
                icon: Icons.home_outlined,
                label: translate('Home'),
                onTap: () {
                  ffi.inputModel.onMobileHome();
                  Navigator.of(ctx).pop();
                },
              ),
              GoldActionTile(
                icon: Icons.apps_rounded,
                label: translate('Apps'),
                onTap: () {
                  ffi.inputModel.onMobileApps();
                  Navigator.of(ctx).pop();
                },
              ),
              GoldActionTile(
                icon: Icons.volume_up_rounded,
                label: translate('Volume up'),
                onTap: () {
                  ffi.inputModel.onMobileVolumeUp();
                },
              ),
              GoldActionTile(
                icon: Icons.volume_down_rounded,
                label: translate('Volume down'),
                onTap: () {
                  ffi.inputModel.onMobileVolumeDown();
                },
              ),
              GoldActionTile(
                icon: Icons.power_settings_new_rounded,
                label: translate('Power'),
                destructive: true,
                onTap: () {
                  ffi.inputModel.onMobilePower();
                  Navigator.of(ctx).pop();
                },
              ),
            ],
          ];

          return SafeArea(
            top: false,
            child: Container(
              constraints: BoxConstraints(maxHeight: maxH),
              decoration: BoxDecoration(
                color: GoldTheme.isDark(ctx) ? GoldTheme.darkBg : GoldTheme.lightBg,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 10),
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: muted.withOpacity(0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  GoldSheetHeader(
                    title: translate('Actions'),
                    subtitle: pi.platform,
                    onClose: () => Navigator.of(ctx).pop(),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          GridView.count(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            crossAxisCount: 4,
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                            childAspectRatio: 0.95,
                            children: tiles,
                          ),
                          if (menus.any((m) => m.onPressed != null)) ...[
                            const SizedBox(height: 14),
                            GoldSectionCard(
                              title: translate('System & Security'),
                              child: Column(
                                children: menus
                                    .where((m) => !m.divider && m.onPressed != null)
                                    .map((m) {
                                  final label = _extractMenuLabel(m.child);
                                  return ListTile(
                                    dense: true,
                                    leading: Icon(
                                      _menuIcon(label),
                                      size: 19,
                                      color: accent,
                                    ),
                                    title: m.child,
                                    trailing: m.trailingIcon ??
                                        Icon(Icons.chevron_right_rounded,
                                            color: muted, size: 20),
                                    onTap: () {
                                      Navigator.of(ctx).pop();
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
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

String _extractMenuLabel(Widget child) {
  if (child is Text) return translate(child.data ?? '');
  if (child is Obx) {
    // Fallback for Obx(Text(...)) items like Block/Unblock input.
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
