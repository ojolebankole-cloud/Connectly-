import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class LegalDocumentPage extends StatelessWidget {
  const LegalDocumentPage({super.key, required this.document});
  final String document;

  static const Map<String, ({String title, String asset})> documents = {
    'privacy': (title: 'Privacy Policy', asset: 'assets/legal/PRIVACY_POLICY.md'),
    'terms': (title: 'Terms of Service', asset: 'assets/legal/TERMS_OF_SERVICE.md'),
    'community': (title: 'Community Guidelines', asset: 'assets/legal/COMMUNITY_GUIDELINES.md'),
    'moderation': (title: 'Moderation & Reporting', asset: 'assets/legal/MODERATION_AND_REPORTING_POLICY.md'),
    'deletion': (title: 'Account Deletion', asset: 'assets/legal/ACCOUNT_DELETION.md'),
    'support': (title: 'Support & Contact', asset: 'assets/legal/SUPPORT_CONTACTS.md'),
    'disclosures': (title: 'Data Collection Disclosures', asset: 'assets/legal/DATA_COLLECTION_DISCLOSURES.md'),
    'licenses': (title: 'Third-party Licenses', asset: 'assets/licenses/THIRD_PARTY_NOTICES.md'),
  };

  @override
  Widget build(BuildContext context) {
    final item = documents[document];
    if (item == null) {
      return const Scaffold(body: Center(child: Text('Document not found.')));
    }
    return Scaffold(
      appBar: AppBar(title: Text(item.title)),
      body: FutureBuilder<String>(
        future: rootBundle.loadString(item.asset),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('This document is currently unavailable.'));
          }
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          return SelectionArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 40),
              child: SelectableText(
                snapshot.data!,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.55),
              ),
            ),
          );
        },
      ),
    );
  }
}
