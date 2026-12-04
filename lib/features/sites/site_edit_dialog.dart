import 'package:flutter/material.dart';

import 'manga_site.dart';

/// Result of the add/edit site dialog.
typedef SiteDraft = ({String name, String url});

/// Shows a dialog to add or edit a site. Returns the entered [SiteDraft], or
/// `null` if the user cancels. The URL is normalized before returning.
Future<SiteDraft?> showSiteEditDialog(
  BuildContext context, {
  String? initialName,
  String? initialUrl,
}) {
  return showDialog<SiteDraft>(
    context: context,
    builder: (_) => _SiteEditDialog(
      initialName: initialName,
      initialUrl: initialUrl,
    ),
  );
}

class _SiteEditDialog extends StatefulWidget {
  const _SiteEditDialog({this.initialName, this.initialUrl});

  final String? initialName;
  final String? initialUrl;

  @override
  State<_SiteEditDialog> createState() => _SiteEditDialogState();
}

class _SiteEditDialogState extends State<_SiteEditDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _urlController;

  bool get _isEditing => widget.initialName != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName ?? '');
    _urlController = TextEditingController(text: widget.initialUrl ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    Navigator.of(context).pop((
      name: _nameController.text.trim(),
      url: MangaSite.normalizeUrl(_urlController.text),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isEditing ? 'Edit site' : 'Add site'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _nameController,
              autofocus: true,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'My reading site',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.bookmark_outline),
              ),
              validator: (value) => (value == null || value.trim().isEmpty)
                  ? 'Enter a name'
                  : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _urlController,
              keyboardType: TextInputType.url,
              autocorrect: false,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                labelText: 'URL',
                hintText: 'example.com',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.link),
              ),
              validator: (value) => MangaSite.normalizeUrl(value ?? '').isEmpty
                  ? 'Enter a URL'
                  : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(_isEditing ? 'Save' : 'Add'),
        ),
      ],
    );
  }
}
