import 'package:flutter/material.dart';
import '../screens/berita_detail_screen.dart';
import '../screens/forum_screen.dart';
import '../screens/pasar_screen.dart';
import '../services/api_service.dart';
import '../services/omni_search.dart';
import '../services/session_service.dart';

Widget contentDestination(
  ApiService api,
  ContentKind kind,
  int id,
  Map<String, dynamic> data,
  SessionSnapshot owner,
) => switch (kind) {
  ContentKind.pasar => PasarScreen(api: api, product: data),
  ContentKind.berita => BeritaDetailScreen(
    api: api,
    title: data['title'],
    content: data['content'],
    date: data['date'],
    imageUrl: data['image'],
  ),
  ContentKind.forum => ForumScreen.post(
    api: api,
    id: id,
    post: data,
    owner: owner,
  ),
};
