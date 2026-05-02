import "package:flutter/material.dart";

import "../app/theme.dart";
import "../services/linko_preferences_service.dart";
import "../widgets/feature_card.dart";
import "../widgets/linko_shell.dart";

class AddConnectionScreen extends StatefulWidget {
  const AddConnectionScreen({super.key});

  @override
  State<AddConnectionScreen> createState() => _AddConnectionScreenState();
}

class _AddConnectionScreenState extends State<AddConnectionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _backendController = TextEditingController();
  final _preferences = LinkoPreferencesService();
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadSavedUrl();
    });
  }

  @override
  void dispose() {
    _backendController.dispose();
    super.dispose();
  }

  Future<void> _loadSavedUrl() async {
    final saved = await _preferences.loadBackendUrl();
    if (!mounted) {
      return;
    }
    setState(() {
      _backendController.text = saved;
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    setState(() {
      _isSaving = true;
    });
    await _preferences.saveBackendUrl(_backendController.text.trim());
    if (!mounted) {
      return;
    }
    setState(() {
      _isSaving = false;
    });
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return LinkoShell(
      title: "Settings",
      subtitle:
          "Keep connection details here so the rest of the app can stay focused on browsing sessions and working inside them.",
      isBlocking: _isSaving,
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(20, 0, 20, 32 + bottomInset),
        children: [
          FeatureCard(
            title: "Desktop backend target",
            body:
                "Use the address of the machine running the Linko backend.\n\nExamples:\nhttp://127.0.0.1:8787\nhttp://10.0.2.2:8787\nhttp://192.168.1.20:8787",
            icon: Icons.link,
            footer: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFormField(
                    controller: _backendController,
                    style: linkoInputTextStyle(context),
                    decoration: const InputDecoration(
                      labelText: "Backend URL",
                      hintText: "http://127.0.0.1:8787",
                    ),
                    validator: (value) {
                      final raw = value?.trim() ?? "";
                      if (raw.isEmpty) {
                        return "Enter the backend URL.";
                      }
                      final uri = Uri.tryParse(raw);
                      if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
                        return "Use a full http or https URL.";
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _isSaving ? null : _save,
                      child: Text(
                        _isSaving ? "Saving..." : "Save and reconnect",
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          FeatureCard(
            title: "Connection tips",
            body:
                "Use `127.0.0.1` on desktop, `10.0.2.2` on Android emulator, or your computer's LAN IP from a physical device.",
            icon: Icons.info_outline,
          ),
        ],
      ),
    );
  }
}
