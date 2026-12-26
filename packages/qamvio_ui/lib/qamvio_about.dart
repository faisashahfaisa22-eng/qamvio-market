import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

const String qamvioFounderName = 'Shah Faisal Safi';
const String qamvioFounderEmail = 'faisalsafi273@gmail.com';
const String qamvioFounderWhatsApp = '+93 773 582 350';
const String _qamvioFounderWhatsAppUrl = 'https://wa.me/93773582350';
const String _qamvioFounderImage = 'packages/qamvio_ui/assets/qamvio_founder.webp';

/// A consistent founder/contact card shared by every QAMVIO application.
class QamvioFounderCard extends StatelessWidget {
  const QamvioFounderCard({super.key});

  Future<void> _open(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Contact actions must not interrupt the app if no handler is available.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: ClipOval(
                child: Image.asset(
                  _qamvioFounderImage,
                  width: 104,
                  height: 104,
                  fit: BoxFit.cover,
                  semanticLabel: 'QAMVIO Founder - $qamvioFounderName',
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'د QAMVIO جوړوونکی',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              qamvioFounderName,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'Founder & Developer',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            const Text(
              'د QAMVIO د مرستې او اړیکې لپاره:',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.email_outlined),
              title: const Text('Email'),
              subtitle: const SelectableText(qamvioFounderEmail),
              onTap: () => _open(Uri.parse('mailto:$qamvioFounderEmail')),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.chat_outlined, color: Colors.green),
              title: const Text('WhatsApp'),
              subtitle: const SelectableText(qamvioFounderWhatsApp),
              onTap: () => _open(Uri.parse(_qamvioFounderWhatsAppUrl)),
            ),
          ],
        ),
      ),
    );
  }
}

/// An app-bar shortcut to the same founder details in all QAMVIO apps.
class QamvioAboutButton extends StatelessWidget {
  const QamvioAboutButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'د QAMVIO په اړه',
        icon: const Icon(Icons.info_outline),
        onPressed: () => showQamvioAboutDialog(context),
      );
}

Future<void> showQamvioAboutDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('About QAMVIO'),
      content: const SizedBox(
        width: 420,
        child: SingleChildScrollView(child: QamvioFounderCard()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('بېرته'),
        ),
      ],
    ),
  );
}
