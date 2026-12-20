import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';

import '../services/api_service.dart';
import 'visitor_access.dart';
import 'profile_identity.dart';
import 'samudera_theme.dart';

class ForumPostCard extends StatelessWidget {
  const ForumPostCard({
    super.key,
    required this.api,
    required this.post,
    required this.onLike,
    required this.onComments,
    this.trailing,
  });

  final ApiService api;
  final Map<String, dynamic> post;
  final VoidCallback? onLike;
  final VoidCallback? onComments;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final date = DateTime.tryParse(post['created_at'] as String? ?? '');
    final liked = post['is_liked_by_me'] as bool;
    final revision = api.session.revision;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: ProfileIdentity(
              api: api,
              profile: post['profile'],
              fallbackName: post['author_name'],
            ),
            subtitle: Text(
              date == null ? '-' : '${date.day}/${date.month}/${date.year}',
            ),
            trailing: trailing,
          ),
          if (post['image'] != null)
            Center(
              child: Image.network(
                post['image'],
                height: 240,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              post['content'],
              style: GoogleFonts.poppins(fontSize: 14),
            ),
          ),
          Wrap(
            children: [
              IconButton(
                tooltip: 'Suka',
                onPressed: onLike,
                icon: Icon(
                  liked ? Icons.favorite : Icons.favorite_border,
                  color: liked ? SamuderaColors.orange : null,
                ),
              ),
              IconButton(
                tooltip: 'Komentar',
                onPressed: onComments,
                icon: const Icon(Icons.chat_bubble_outline),
              ),
              IconButton(
                tooltip: 'Bagikan',
                onPressed: () async {
                  if (api.session.revision != revision) return;
                  if (!api.session.hasSession) {
                    await VisitorAccess.require(context, api);
                    return;
                  }
                  SharePlus.instance.share(
                    ShareParams(
                      text:
                          'Cek diskusi ini dari ${post['author_name']}:\n\n${post['content']}',
                    ),
                  );
                },
                icon: const Icon(Icons.share_outlined),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              '${post['likes_count']} suka · ${post['comments_count']} komentar',
            ),
          ),
        ],
      ),
    );
  }
}
