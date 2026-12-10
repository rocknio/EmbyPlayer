import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';
import '../error_text.dart';

/// 用用户名密码登录当前链路上的那台 Emby。配置向导里用；登录失效后首页也会用它。
class EmbyLoginForm extends ConsumerStatefulWidget {
  const EmbyLoginForm({super.key, this.onLoggedIn});

  final VoidCallback? onLoggedIn;

  @override
  ConsumerState<EmbyLoginForm> createState() => _EmbyLoginFormState();
}

class _EmbyLoginFormState extends ConsumerState<EmbyLoginForm> {
  final _user = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_user.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = '填用户名和密码');
      return;
    }
    FocusScope.of(context).unfocus();
    final session = ref.read(embySessionProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await session.login(_user.text.trim(), _password.text);
      // 密码不留在输入框里
      _password.clear();
      if (!mounted) return;
      widget.onLoggedIn?.call();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = describeError(e, loggingIn: true));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _user,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.username],
            decoration: const InputDecoration(labelText: 'Emby 用户名'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: _obscure,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: '密码',
              suffixIcon: IconButton(
                tooltip: _obscure ? '显示密码' : '隐藏密码',
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(
                  _obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy ? null : _submit,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.login, size: 18),
            label: const Text('登录'),
          ),
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(
              error,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 13,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
