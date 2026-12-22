// PIN Shift's sheets (DESIGN.md §5.19, R13): "Saved vectors" (choose,
// add, save the typed vector, edit, delete; the states of the saved set and
// the experimental vault group) and the add / edit form. Both are drawn
// from the view's state and rebuild with it; every full wipe closes them.
part of 'pin_shift_view.dart';

/// A sheet's title: `title3`, names the route.
Widget _sheetTitle(BuildContext context, String text) => Semantics(
      header: true,
      namesRoute: true,
      child: Text(text,
          style: Ds.of(context).text.title3.copyWith(
                color: Ds.of(context).colors.label,
              )),
    );

/// A row that cannot be used right now (§5.18: faded).
Widget _dimmed(Widget row, {required bool enabled}) =>
    enabled ? row : Opacity(opacity: Ds.disabledOpacity, child: row);

/// The "Saved vectors" sheet. A choice closes it (a picker, R13); actions
/// close it before their form or alert opens (one sheet or alert at a
/// time, §3.7).
class _SavedSheet extends StatelessWidget {
  const _SavedSheet({required this.view});

  final _PinShiftViewState view;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: view._sheets,
        builder: (context, _) => PinSurface(
          onPage: true,
          child: Semantics(
            identifier: 'pin_shift_saved_sheet',
            container: true,
            explicitChildNodes: true,
            child: Builder(builder: _body),
          ),
        ),
      );

  Widget _body(BuildContext sheet) {
    final l = AppLocalizations.of(sheet)!;
    final ds = Ds.of(sheet);
    final v = view;
    final pad = PinGroup.rowPadding(sheet);
    final chosen = v._selected;
    final note = ds.text.footnote.copyWith(color: ds.colors.label2);
    final sections = <Widget>[];

    // The state of the saved set.
    switch (v._load) {
      case _Load.loading:
        sections.add(Semantics(
          identifier: 'pin_shift_saved_loading',
          container: true,
          child: const SizedBox(
            height: DsSize.hit,
            child: Center(child: DsSpinner()),
          ),
        ));
      case _Load.error:
        // Never "nothing saved": the keychain could not be read right now.
        sections.add(Semantics(
          identifier: 'pin_shift_vector_read_error',
          container: true,
          child: PinNotice(
            l.pinShiftVectorReadError,
            kind: PinNoticeKind.error,
            action: DsButton.inline(
              label: l.retry,
              semanticsIdentifier: 'pin_shift_vector_retry',
              onPressed: v._retryLoad,
            ),
          ),
        ));
      case _Load.foreign:
        sections.add(Semantics(
          identifier: 'pin_shift_vectors_foreign',
          container: true,
          child: PinNotice(
            v._foreign == ShiftVectorFailure.corrupt
                ? l.pinShiftVectorsCorrupt
                : l.pinShiftVectorsOtherAccount,
            kind: PinNoticeKind.error,
            action: DsButton.inline(
              label: l.pinShiftVectorsDiscard,
              destructive: true,
              semanticsIdentifier: 'pin_shift_vectors_discard',
              onPressed: v._busy
                  ? null
                  : () => v._fromSaved(sheet, v._discardForeign),
            ),
          ),
        ));
      case _Load.ready:
        break;
    }

    // What to choose from, once there is something (or the vault is on).
    if (v._local.isNotEmpty || v._vault.isNotEmpty || v._vaultOn) {
      sections.add(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PinGroup(children: [
            OptionRow(
              label: l.pinShiftTypeByHand,
              chosen: chosen == null,
              identifier: 'pin_shift_pick_manual',
              padding: pad,
              onTap: () => v._fromSaved(sheet, () => v._pick(null)),
            ),
            for (final (i, c) in v._local.indexed)
              OptionRow(
                label: c.name,
                chosen: v._selectedId == c.id,
                identifier: 'pin_shift_pick_$i',
                padding: pad,
                onTap: () => v._fromSaved(sheet, () => v._pick(c.id)),
              ),
          ]),
          if (v._full)
            Semantics(
              identifier: 'pin_shift_vectors_full',
              container: true,
              child: SectionFooter(l.pinShiftVectorsFull(kMaxShiftVectors)),
            ),
        ],
      ));
    }

    // Experimental: read from the Bitwarden vault (memory only).
    if (v._vaultOn) {
      final Widget body = switch (v._vaultLoad) {
        _VaultLoad.loading => Semantics(
            identifier: 'pin_shift_vault_loading',
            container: true,
            child: Padding(
              padding: pad,
              child: Row(children: [
                const DsSpinner(size: 14),
                const SizedBox(width: DsSize.s8),
                Expanded(child: Text(l.pinShiftVaultLoading, style: note)),
              ]),
            ),
          ),
        _VaultLoad.error => Semantics(
            identifier: 'pin_shift_vault_error',
            container: true,
            child: PinNotice(
              l.pinShiftVaultError,
              kind: PinNoticeKind.error,
              action: DsButton.inline(
                label: l.retry,
                semanticsIdentifier: 'pin_shift_vault_retry',
                onPressed: v._retryVault,
              ),
            ),
          ),
        _ when v._vault.isEmpty => Semantics(
            identifier: 'pin_shift_vault_empty',
            container: true,
            child: Padding(
              padding: pad,
              child: Text(l.pinShiftVaultEmpty, style: note),
            ),
          ),
        _ => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PinGroup(children: [
                for (final (i, c) in v._vault.indexed)
                  OptionRow(
                    label: c.name,
                    chosen: v._selectedId == c.id,
                    identifier: 'pin_shift_pick_vault_$i',
                    padding: pad,
                    onTap: () => v._fromSaved(sheet, () => v._pick(c.id)),
                  ),
              ]),
              SectionFooter(l.pinShiftVaultEntryHelp),
            ],
          ),
      };
      sections.add(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [SectionHeader(l.pinShiftVaultSection), body],
      ));
    }

    // Actions on the set and on the chosen vector.
    final typedOk = _FieldCheck(v._vecCtrl.text, v._length).ok;
    final canAdd = v._canSave && !v._full;
    final idle = !v._busy;
    final actions = <Widget>[
      if (chosen == null && canAdd)
        _dimmed(
          NavRow(
            label: l.pinShiftSaveTyped,
            identifier: 'pin_shift_save_typed',
            padding: pad,
            onTap: typedOk && idle
                ? () => v._fromSaved(
                    sheet, () => v._openForm(vector: v._vecCtrl.text))
                : null,
          ),
          enabled: typedOk && idle,
        ),
      if (canAdd)
        _dimmed(
          NavRow(
            label: l.pinShiftAddVectorRow,
            identifier: 'pin_shift_add',
            padding: pad,
            onTap: idle ? () => v._fromSaved(sheet, v._openForm) : null,
          ),
          enabled: idle,
        ),
      if (chosen != null && !chosen.fromVault && v._canSave)
        _dimmed(
          NavRow(
            label: l.pinShiftFormEdit(chosen.name),
            identifier: 'pin_shift_vector_edit',
            padding: pad,
            onTap: idle
                ? () => v._fromSaved(
                    sheet, () => v._openForm(editId: chosen.id))
                : null,
          ),
          enabled: idle,
        ),
      if (chosen != null && chosen.fromVault && canAdd)
        _dimmed(
          NavRow(
            label: l.pinShiftVectorSave,
            link: true,
            identifier: 'pin_shift_vector_keep',
            padding: pad,
            onTap: idle && chosen.digits != null
                ? () => v._fromSaved(sheet, v._keepVaultVector)
                : null,
          ),
          enabled: idle && chosen.digits != null,
        ),
    ];
    if (actions.isNotEmpty) sections.add(PinGroup(children: actions));

    if (chosen != null && !chosen.fromVault && v._canSave) {
      sections.add(PinGroup(children: [
        _dimmed(
          DestructiveRow(
            label: l.pinShiftDeleteRow(chosen.name),
            identifier: 'pin_shift_vector_delete',
            padding: pad,
            onTap: idle ? () => v._fromSaved(sheet, v._deleteChosen) : null,
          ),
          enabled: idle,
        ),
      ]));
    }

    // The long explanation is a Learn page (§6).
    sections.add(PinGroup(children: [
      NavRow(
        label: l.pinShiftVectorSaveInfo,
        identifier: 'pin_shift_vector_save_info',
        padding: pad,
        onTap: () => v._fromSaved(sheet, v._openSaving),
      ),
    ]));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sheetTitle(sheet, l.pinShiftSavedVectors),
        const SizedBox(height: DsSize.s12),
        ...pinSpaced(sections, DsSize.s16),
      ],
    );
  }
}

/// The add / edit form of a saved vector: a name, the vector (typed,
/// generated, or — when editing — left empty to keep the saved one), its
/// length (a list pushed inside the sheet), Save and Cancel. Swiping it
/// away is Cancel.
class _FormSheet extends StatefulWidget {
  const _FormSheet({required this.view, required this.form});

  final _PinShiftViewState view;

  /// The form this sheet was opened for (its title while it closes).
  final _Form form;

  @override
  State<_FormSheet> createState() => _FormSheetState();
}

class _FormSheetState extends State<_FormSheet> {
  /// The name has focus when the form opens.
  final _nameFocus = FocusNode(debugLabel: 'pin_shift_name');

  /// The vector field's focus: a short vector is reported once it is left.
  final _vecFocus = FocusNode(debugLabel: 'pin_shift_form_vector');

  _PinShiftViewState get view => widget.view;
  _Form get form => widget.form;

  @override
  void initState() {
    super.initState();
    _vecFocus.addListener(_onFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nameFocus.requestFocus();
    });
  }

  void _onFocus() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _vecFocus.removeListener(_onFocus);
    _vecFocus.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: view._sheets,
        builder: (context, _) => PinSurface(
          onPage: true,
          child: Semantics(
            identifier: 'pin_shift_form',
            container: true,
            explicitChildNodes: true,
            child: Builder(builder: _body),
          ),
        ),
      );

  Widget _body(BuildContext sheet) {
    final l = AppLocalizations.of(sheet)!;
    final v = view;
    final pad = PinGroup.rowPadding(sheet);
    final open = identical(v._form, form);
    final picking = open && v._formPicking;
    final edit = !form.isNew;
    final problem = open ? v._nameProblem(l) : null;
    final vecLabel = edit ? l.pinShiftVectorNewLabel : l.pinShiftFieldVector;
    final fields = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sheetTitle(sheet,
            edit ? l.pinShiftFormEdit(form.editName ?? '') : l.pinShiftFormNew),
        const SizedBox(height: DsSize.s12),
        // The name is kept encrypted like the vector: the hardened field
        // (no keyboard learning, suggestions or autofill), any script.
        PinBlock(
          title: l.pinShiftNameLabel,
          children: [
            PinSecretField(
              controller: v._nameCtrl,
              focusNode: _nameFocus,
              identifier: 'pin_shift_name',
              wipeGeneration: v._fieldGen,
              obscure: false,
              keyboardType: TextInputType.text,
              labelText: l.pinShiftNameLabel,
              hintText: l.pinShiftNameHint,
              helperText: l.pinShiftNameHelp,
              errorText: problem,
              onChanged: v._nameEdited,
            ),
          ],
        ),
        const SizedBox(height: DsSize.s16),
        PinBlock(
          title: l.pinShiftSectionVector,
          children: [
            PinSecretField(
              controller: v._formVecCtrl,
              focusNode: _vecFocus,
              identifier: 'pin_shift_form_vector',
              wipeGeneration: v._fieldGen,
              obscure: !v._showFormVector,
              pasteOnlyMenu: true,
              monospace: true,
              textDirection: TextDirection.ltr,
              keyboardType: TextInputType.number,
              labelText: vecLabel,
              hintText: l.pinShiftDigitsCount(v._formLength),
              helperText: edit ? l.pinShiftVectorKeepHelp : null,
              errorText: open
                  ? v._formVectorError(l, typing: _vecFocus.hasFocus)
                  : null,
              onChanged: v._formVectorEdited,
              suffixIcon: PinEyeToggle(
                identifier: 'pin_shift_form_vector_eye',
                shown: v._showFormVector,
                showLabel: l.pinShowField(vecLabel),
                hideLabel: l.pinHideField(vecLabel),
                onPressed: v._toggleFormVector,
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: DsButton.inline(
                label: l.pinShiftGenerate,
                semanticsIdentifier: 'pin_shift_generate',
                onPressed: open && !v._busy ? v._generate : null,
              ),
            ),
            if (open && v._generated)
              Semantics(
                identifier: 'pin_shift_generated_note',
                container: true,
                child: PinNotice(l.pinShiftGeneratedShort,
                    kind: PinNoticeKind.warning),
              ),
          ],
        ),
        const SizedBox(height: DsSize.s16),
        PinGroup(children: [
          ValueRow(
            label: l.pinShiftSectionLength,
            value: l.pinShiftDigitsCount(v._formLength),
            identifier: 'pin_shift_form_len',
            padding: pad,
            onTap: open ? () => v._setFormPicking(true) : null,
          ),
        ]),
        if (open && v._formFailed) ...[
          const SizedBox(height: DsSize.s12),
          Semantics(
            identifier: 'pin_shift_save_error',
            container: true,
            liveRegion: true,
            child: PinNotice(l.pinShiftVectorSaveError,
                kind: PinNoticeKind.error),
          ),
        ],
        SectionFooter(l.pinShiftSaveFooter),
        const SizedBox(height: DsSize.s20),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(maxWidth: DsButton.primaryMaxWidth),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DsButton.neutral(
                  label: l.pinShiftVectorSaveReplace,
                  glyph: AppGlyph.lock,
                  busy: open && v._busy,
                  semanticsIdentifier: 'pin_shift_vector_save',
                  onPressed:
                      open && v._formReady(l) ? () => v._saveForm(sheet) : null,
                ),
                const SizedBox(height: DsSize.s12),
                DsButton.neutral(
                  label: l.cancel,
                  semanticsIdentifier: 'pin_shift_vector_cancel',
                  onPressed: v._busy ? null : () => Navigator.of(sheet).pop(),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    // The length list is pushed inside the sheet (R13); the fields stay
    // mounted (and keep their state) under it.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (picking) _lengths(sheet, l, pad),
        Offstage(
          offstage: picking,
          child: TickerMode(enabled: !picking, child: fields),
        ),
      ],
    );
  }

  Widget _lengths(BuildContext sheet, AppLocalizations l, EdgeInsetsDirectional pad) {
    final v = view;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: DsButton.text(
            label: l.stripBack,
            glyph: AppGlyph.chevronBackward,
            semanticsIdentifier: 'pin_shift_form_len_back',
            onPressed: () => v._setFormPicking(false),
          ),
        ),
        _sheetTitle(sheet, l.pinShiftSectionLength),
        const SizedBox(height: DsSize.s12),
        PinGroup(children: [
          for (var n = kShiftMinLength; n <= kShiftMaxLength; n++)
            OptionRow(
              label: l.pinShiftDigitsCount(n),
              chosen: n == v._formLength,
              identifier: 'pin_shift_form_len_$n',
              padding: pad,
              onTap: () => v._setFormLength(n),
            ),
        ]),
      ],
    );
  }
}
