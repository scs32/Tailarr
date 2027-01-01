import 'package:flutter/material.dart';
import 'package:lunasea/api/tailarr_server/requests.dart';
import 'package:lunasea/core.dart';

class TailarrServerDialogs {
  /// Generic destructive-action confirmation. Returns true when confirmed.
  Future<bool> confirmAction(
    BuildContext context, {
    required String title,
    required String message,
    String buttonText = 'Confirm',
    Color buttonColor = LunaColours.red,
  }) async {
    bool _flag = false;

    void _confirm() {
      _flag = true;
      Navigator.of(context, rootNavigator: true).pop();
    }

    await LunaDialog.dialog(
      context: context,
      title: title,
      buttons: [
        LunaDialog.button(
          text: buttonText,
          textColor: buttonColor,
          onPressed: _confirm,
        ),
      ],
      content: [
        LunaDialog.textContent(text: message),
      ],
      contentPadding: LunaDialog.textDialogContentPadding(),
    );
    return _flag;
  }

  /// Choose one of [options]. Null: nothing was chosen.
  Future<int?> pick(
    BuildContext context, {
    required String title,
    required List<RequestOption> options,
    required int? chosen,
  }) async {
    int? picked;
    await LunaDialog.dialog(
      context: context,
      title: title,
      content: [
        for (final (index, one) in options.indexed)
          LunaDialog.tile(
            icon: one.id == chosen
                ? Icons.check_circle_rounded
                : Icons.portrait_rounded,
            iconColor: LunaColours().byListIndex(index),
            text: one.name,
            subtitle: one.note.isEmpty
                ? null
                : LunaDialog.richText(
                    children: [LunaDialog.bolded(text: one.note)],
                  ) as RichText,
            onTap: () {
              picked = one.id;
              Navigator.of(context, rootNavigator: true).pop();
            },
          ),
      ],
      contentPadding: LunaDialog.listDialogContentPadding(),
    );
    return picked;
  }

  /// Ask why a request is declined. Null: it isn't.
  Future<String?> declineReason(
    BuildContext context, {
    required String message,
  }) async {
    final form = GlobalKey<FormState>();
    final text = TextEditingController();
    String? reason;

    void send() {
      if (!form.currentState!.validate()) return;
      reason = text.text.trim();
      Navigator.of(context, rootNavigator: true).pop();
    }

    await LunaDialog.dialog(
      context: context,
      title: 'Decline Request',
      buttons: [
        LunaDialog.button(
          text: 'Decline',
          textColor: LunaColours.red,
          onPressed: send,
        ),
      ],
      content: [
        LunaDialog.textContent(text: message),
        Form(
          key: form,
          child: LunaDialog.textFormInput(
            controller: text,
            title: 'Why not?',
            onSubmitted: (_) => send(),
            validator: (value) => (value ?? '').trim().isEmpty
                ? 'Write a few words first'
                : null,
          ),
        ),
      ],
      contentPadding: LunaDialog.inputTextDialogContentPadding(),
    );
    return reason;
  }
}
