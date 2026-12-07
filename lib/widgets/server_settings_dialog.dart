import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/api_service.dart';

class ServerSettingsDialog extends StatefulWidget {
  const ServerSettingsDialog({super.key});

  @override
  State<ServerSettingsDialog> createState() => _ServerSettingsDialogState();
}

class _ServerSettingsDialogState extends State<ServerSettingsDialog> {
  final _urlCtrl = TextEditingController();
  bool _loading = false;
  bool _testing = false;
  bool _testPassed = false;
  String? _testResult;
  bool _saved = false;

  bool get _isAndroidPhoneHint =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    final existing = ApiService.runtimeBaseUrl.trim();
    if (existing.isNotEmpty) {
      _urlCtrl.text = existing;
    } else if (ApiService.needsLanServerOnPhone) {
      _urlCtrl.text = '';
    } else {
      _urlCtrl.text = ApiService.baseUrl;
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    final url = _urlCtrl.text.trim();
    setState(() {
      _testing = true;
      _testResult = null;
    });
    try {
      final health = await ApiService.checkHealthAt(url);
      if (!mounted) return;
      var detail = '';
      if (health['ok'] == true) {
        detail =
            ' (database: ${health['db']?.toString().split('/').last ?? 'ready'})';
      }
      setState(() {
        _testing = false;
        _testPassed = true;
        _testResult = 'Connected! Backend health OK.$detail';
      });
    } catch (e) {
      if (!mounted) return;
      final message = e.toString().replaceFirst('Exception: ', '');
      setState(() {
        _testing = false;
        _testPassed = false;
        _testResult =
            'Could not reach this address.\n'
            '1) Backend running? (npm run start)\n'
            '2) Same Wi-Fi as this phone?\n'
            '3) Windows Firewall allows port 8000?\n'
            '($message)';
      });
    }
  }

  Future<void> _save() async {
    setState(() => _loading = true);
    final normalized = await _persistUrl(_urlCtrl.text);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _saved = true;
      _urlCtrl.text = normalized;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          normalized.isEmpty
              ? 'Server reset to default settings.'
              : 'Saved: $normalized - try Sign In again.',
        ),
      ),
    );
  }

  Future<String> _persistUrl(String raw) async {
    await ApiService.setRuntimeBaseUrl(raw);
    return ApiService.runtimeBaseUrl;
  }

  Future<void> _saveAndClose() async {
    await _save();
    if (!mounted) return;
    if (_testPassed || _urlCtrl.text.trim().isNotEmpty) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final gold = theme.colorScheme.secondary;
    final caption = isDark ? const Color(0xFFAEB9C6) : const Color(0xFF5B697A);

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      title: const Row(
        children: [
          Icon(Icons.dns_rounded, size: 22),
          SizedBox(width: 10),
          Flexible(child: Text('Connect to PC backend')),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_isAndroidPhoneHint) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF2A2418)
                        : const Color(0xFFFFF4D8),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: gold.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    'Real phones cannot use 10.0.2.2 (that is emulator-only).\n'
                    'Enter your PC Wi-Fi IP from the backend console '
                    '(look for "Phone: http://192.168.../api").',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: isDark ? const Color(0xFFF0E3C8) : caption,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Text(
                'Quick steps',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '1. On PC: cd backend -> npm run start\n'
                '2. Copy the Phone URL printed in the terminal\n'
                '3. Paste below (or paste only the IP like 192.168.1.20)\n'
                '4. Tap Test Connection -> Save',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: caption,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF192430)
                      : const Color(0xFFFBF5E7),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: gold.withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Currently using',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      ApiService.baseUrl,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (ApiService.needsLanServerOnPhone) ...[
                      const SizedBox(height: 6),
                      Text(
                        'This address will not work on a real phone until you save a LAN IP.',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.35,
                          color: gold,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _urlCtrl,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'PC address',
                  hintText: '192.168.1.20   or   http://192.168.1.20:8000/api',
                  prefixIcon: Icon(Icons.link),
                  helperText: 'IP alone is enough - we add :8000/api for you',
                ),
                onFieldSubmitted: (_) => _testConnection(),
              ),
              if (_testResult != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _testPassed
                        ? const Color(0xFF1E3928)
                        : const Color(0xFF3A2424),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color:
                          (_testPassed
                                  ? const Color(0xFF4CBE8B)
                                  : const Color(0xFFE37C6D))
                              .withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        _testPassed
                            ? Icons.check_circle_rounded
                            : Icons.error_rounded,
                        size: 20,
                        color: _testPassed
                            ? const Color(0xFF6BD7A4)
                            : const Color(0xFFF09C8F),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _testResult!,
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: Color(0xFFF4EAD6),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_saved && _testResult == null) ...[
                const SizedBox(height: 12),
                const Text(
                  'Saved.',
                  style: TextStyle(
                    color: Color(0xFF6BD7A4),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            await Clipboard.setData(ClipboardData(text: ApiService.baseUrl));
            if (mounted) {
              messenger.showSnackBar(
                const SnackBar(content: Text('Server URL copied')),
              );
            }
          },
          child: const Text('Copy'),
        ),
        TextButton(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            _urlCtrl.clear();
            await ApiService.setRuntimeBaseUrl('');
            if (!mounted) return;
            setState(() {
              _testResult = null;
              _saved = true;
            });
            messenger.showSnackBar(
              const SnackBar(content: Text('Server reset to default.')),
            );
          },
          child: const Text('Reset'),
        ),
        TextButton(
          onPressed: _testing ? null : _testConnection,
          child: Text(_testing ? 'Testing...' : 'Test'),
        ),
        ElevatedButton(
          onPressed: _loading ? null : _saveAndClose,
          child: Text(_loading ? 'Saving...' : 'Save'),
        ),
      ],
    );
  }
}
