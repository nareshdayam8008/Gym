import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/auth.dart';
import '../widgets/common.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final email = TextEditingController(), password = TextEditingController();
  final server = TextEditingController(text: api.baseUrl);
  String? error;
  bool busy = false, obscure = true;

  Future<void> submit() async {
    setState(() { busy = true; error = null; });
    try {
      if (Api.needsServerUrl) {
        if (server.text.trim().isEmpty) throw ApiException(0, 'Enter your gym server address');
        await api.setServer(server.text);
      }
      await context.read<AuthState>().login(email.text.trim(), password.text);
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF0F172A), Color(0xFF1E1B4B)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: AutofillGroup(
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Center(
                          child: Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(14)),
                              child: const Icon(Icons.fitness_center, color: Colors.white, size: 28)),
                        ),
                        const SizedBox(height: 12),
                        const Text('Gym Admin', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                        const Text('Sign in to manage your gym', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
                        const SizedBox(height: 22),
                        if (error != null)
                          Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(8)),
                            child: Text(error!, style: const TextStyle(color: badRed)),
                          ),
                        if (Api.needsServerUrl) ...[
                          TextField(controller: server, keyboardType: TextInputType.url, autocorrect: false,
                              decoration: const InputDecoration(labelText: 'Server address', hintText: 'https://gym.example.com', prefixIcon: Icon(Icons.dns_outlined))),
                          const SizedBox(height: 14),
                        ],
                        TextField(controller: email, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.username],
                            decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.mail_outline))),
                        const SizedBox(height: 14),
                        TextField(
                          controller: password, obscureText: obscure, autofillHints: const [AutofillHints.password], onSubmitted: (_) => submit(),
                          decoration: InputDecoration(labelText: 'Password', prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(tooltip: obscure ? 'Show password' : 'Hide password', icon: Icon(obscure ? Icons.visibility : Icons.visibility_off),
                                  onPressed: () => setState(() => obscure = !obscure))),
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                          onPressed: busy ? null : submit,
                          child: busy ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Sign In'),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
