import 'dart:convert';
import 'package:chewie/chewie.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

const String kFavoritesPrefsKey = 'streambox_favorite_urls';
const String kCustomPlaylistsPrefsKey = 'streambox_custom_playlists';
const String kActivePlaylistIdPrefsKey = 'streambox_active_playlist_id';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
    DeviceOrientation.portraitUp,
  ]);
  runApp(const StreamBoxApp());
}

class StreamBoxApp extends StatelessWidget {
  const StreamBoxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: <LogicalKeySet, Intent>{
        LogicalKeySet(LogicalKeyboardKey.select): const ActivateIntent(),
      },
      child: MaterialApp(
        title: 'StreamBox TV',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: const Color(0xFF141414),
          colorScheme: const ColorScheme.dark(
            primary: Color(0xFFE50914),
            secondary: Color(0xFFE50914),
          ),
          useMaterial3: true,
        ),
        home: const HomeScreen(),
      ),
    );
  }
}

class PlaylistSource {
  final String id;
  final String name;
  final String url;
  final bool isPreset;

  const PlaylistSource({
    required this.id,
    required this.name,
    required this.url,
    this.isPreset = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
      };

  factory PlaylistSource.fromJson(Map<String, dynamic> json) => PlaylistSource(
        id: json['id'] as String,
        name: json['name'] as String,
        url: json['url'] as String,
        isPreset: false,
      );
}

const List<PlaylistSource> kPresetPlaylists = [
  PlaylistSource(
    id: 'preset_global',
    name: 'Global (iptv-org)',
    url: 'https://iptv-org.github.io/iptv/index.m3u',
    isPreset: true,
  ),
  PlaylistSource(
    id: 'preset_in',
    name: 'India (iptv-org)',
    url: 'https://iptv-org.github.io/iptv/countries/in.m3u',
    isPreset: true,
  ),
  PlaylistSource(
    id: 'preset_pk',
    name: 'Pakistan (iptv-org)',
    url: 'https://iptv-org.github.io/iptv/countries/pk.m3u',
    isPreset: true,
  ),
  PlaylistSource(
    id: 'preset_us',
    name: 'United States (iptv-org)',
    url: 'https://iptv-org.github.io/iptv/countries/us.m3u',
    isPreset: true,
  ),
];

class TvChannel {
  final String name;
  final String url;
  final String logo;
  final String category;
  final String countryCode;
  final String advertisedQuality;

  const TvChannel({
    required this.name,
    required this.url,
    required this.logo,
    required this.category,
    required this.countryCode,
    required this.advertisedQuality,
  });
}

class CategoryInfo {
  final String id;
  final String title;
  final IconData icon;
  final Color color;

  const CategoryInfo({
    required this.id,
    required this.title,
    required this.icon,
    required this.color,
  });
}

const List<CategoryInfo> kCategories = [
  CategoryInfo(id: 'Favorites', title: 'Favorites', icon: Icons.star, color: Color(0xFFFFB300)),
  CategoryInfo(id: 'All', title: 'All', icon: Icons.apps, color: Color(0xFF607D8B)),
  CategoryInfo(id: 'Kids', title: 'Kids', icon: Icons.child_care, color: Color(0xFFFF9800)),
  CategoryInfo(id: 'Movies', title: 'Movies', icon: Icons.movie, color: Color(0xFFE50914)),
  CategoryInfo(id: 'Sports', title: 'Sports', icon: Icons.sports_soccer, color: Color(0xFF4CAF50)),
  CategoryInfo(id: 'News', title: 'News', icon: Icons.newspaper, color: Color(0xFF2196F3)),
  CategoryInfo(id: 'Music', title: 'Music', icon: Icons.music_note, color: Color(0xFF9C27B0)),
  CategoryInfo(id: 'Entertainment', title: 'Entertainment', icon: Icons.tv, color: Color(0xFF00BCD4)),
];

const Map<String, String> kCountryNames = {
  'ALL': 'All Countries',
  'US': 'United States',
  'GB': 'United Kingdom',
  'UK': 'United Kingdom',
  'CA': 'Canada',
  'AU': 'Australia',
  'IN': 'India',
  'PK': 'Pakistan',
  'ES': 'Spain',
  'MX': 'Mexico',
  'FR': 'France',
  'DE': 'Germany',
  'IT': 'Italy',
  'BR': 'Brazil',
  'JP': 'Japan',
  'KR': 'South Korea',
  'AE': 'UAE',
  'SA': 'Saudi Arabia',
  'TR': 'Turkey',
  'OTHER': 'Other / International',
};

String countryDisplayName(String code) => kCountryNames[code] ?? code;

List<TvChannel> parseM3uPlaylist(String rawText) {
  final List<TvChannel> channels = [];
  final lines = rawText.split('\n');

  final logoRegex = RegExp(r'tvg-logo="([^"]*)"');
  final groupRegex = RegExp(r'group-title="([^"]*)"');
  final countryAttrRegex = RegExp(r'tvg-country="([^"]*)"');
  final idCountryRegex = RegExp(r'tvg-id="[^"]*\.([a-zA-Z]{2})(?:@|")');
  final qualityRegex = RegExp(r'\((\d{3,4}p)\)', caseSensitive: false);

  String? currentName;
  String currentLogo = '';
  String currentGroup = '';
  String currentCountry = 'OTHER';
  String currentQuality = 'Auto';

  for (final rawLine in lines) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;

    if (line.startsWith('#EXTINF')) {
      currentLogo = logoRegex.firstMatch(line)?.group(1) ?? '';
      currentGroup = (groupRegex.firstMatch(line)?.group(1) ?? '').toLowerCase();

      final attrCountry = countryAttrRegex.firstMatch(line)?.group(1)?.trim().toUpperCase();
      final idCountry = idCountryRegex.firstMatch(line)?.group(1)?.trim().toUpperCase();
      currentCountry = (attrCountry != null && attrCountry.isNotEmpty)
          ? attrCountry
          : (idCountry != null && idCountry.isNotEmpty ? idCountry : 'OTHER');

      final commaIndex = line.lastIndexOf(',');
      currentName = commaIndex != -1 ? line.substring(commaIndex + 1).trim() : 'Unknown Channel';
      currentQuality = qualityRegex.firstMatch(currentName)?.group(1) ?? 'Auto';
    } else if (!line.startsWith('#') && currentName != null) {
      final matchedCategory = _mapGroupToCategory(currentGroup);
      channels.add(
        TvChannel(
          name: currentName,
          url: line,
          logo: currentLogo,
          category: matchedCategory,
          countryCode: currentCountry,
          advertisedQuality: currentQuality,
        ),
      );
      currentName = null;
    }
  }
  return channels;
}

String _mapGroupToCategory(String rawGroup) {
  if (rawGroup.contains('kid') || rawGroup.contains('animation') || rawGroup.contains('cartoon')) {
    return 'Kids';
  }
  if (rawGroup.contains('movie') || rawGroup.contains('cinema') || rawGroup.contains('film') || rawGroup.contains('vod')) {
    return 'Movies';
  }
  if (rawGroup.contains('sport') || rawGroup.contains('cricket') || rawGroup.contains('football')) {
    return 'Sports';
  }
  if (rawGroup.contains('news')) {
    return 'News';
  }
  if (rawGroup.contains('music')) {
    return 'Music';
  }
  return 'Entertainment';
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchController = TextEditingController();

  List<PlaylistSource> _customPlaylists = [];
  PlaylistSource _activePlaylist = kPresetPlaylists.first;

  List<TvChannel> _allChannels = [];
  Set<String> _favoriteUrls = {};
  List<String> _availableCountries = ['ALL'];

  String _selectedCategory = 'All';
  String _selectedCountry = 'ALL';
  String _searchQuery = '';
  bool _isLoading = true;
  String? _errorMessage;

  List<PlaylistSource> get _allPlaylists => [...kPresetPlaylists, ..._customPlaylists];

  @override
  void initState() {
    super.initState();
    _initAppData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _initAppData() async {
    final prefs = await SharedPreferences.getInstance();

    final savedFavs = prefs.getStringList(kFavoritesPrefsKey) ?? [];
    final rawCustom = prefs.getString(kCustomPlaylistsPrefsKey);
    List<PlaylistSource> loadedCustom = [];
    if (rawCustom != null && rawCustom.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCustom) as List<dynamic>;
        loadedCustom = decoded
            .map((e) => PlaylistSource.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {}
    }

    final savedActiveId = prefs.getString(kActivePlaylistIdPrefsKey);
    final combined = [...kPresetPlaylists, ...loadedCustom];
    final active = combined.firstWhere(
      (p) => p.id == savedActiveId,
      orElse: () => kPresetPlaylists.first,
    );

    if (!mounted) return;
    setState(() {
      _favoriteUrls = savedFavs.toSet();
      _customPlaylists = loadedCustom;
      _activePlaylist = active;
    });

    await _loadPlaylist();
  }

  Future<void> _saveCustomPlaylists() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(_customPlaylists.map((p) => p.toJson()).toList());
    await prefs.setString(kCustomPlaylistsPrefsKey, encoded);
  }

  Future<void> _selectPlaylist(PlaylistSource playlist) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kActivePlaylistIdPrefsKey, playlist.id);
    setState(() {
      _activePlaylist = playlist;
      _selectedCountry = 'ALL';
      _selectedCategory = 'All';
    });
    await _loadPlaylist();
  }

  Future<void> _toggleFavorite(TvChannel channel) async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      if (_favoriteUrls.contains(channel.url)) {
        _favoriteUrls.remove(channel.url);
      } else {
        _favoriteUrls.add(channel.url);
      }
    });
    await prefs.setStringList(kFavoritesPrefsKey, _favoriteUrls.toList());
  }

  Future<void> _loadPlaylist() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final response = await http
          .get(Uri.parse(_activePlaylist.url))
          .timeout(const Duration(seconds: 35));
      if (response.statusCode != 200) {
        throw Exception('Server returned code ${response.statusCode}');
      }
      final parsed = await compute(parseM3uPlaylist, response.body);

      final Map<String, int> countryCounts = {};
      for (final ch in parsed) {
        countryCounts[ch.countryCode] = (countryCounts[ch.countryCode] ?? 0) + 1;
      }
      final sortedCountries = countryCounts.keys.toList()
        ..sort((a, b) => (countryCounts[b] ?? 0).compareTo(countryCounts[a] ?? 0));

      if (!mounted) return;
      setState(() {
        _allChannels = parsed;
        _availableCountries = ['ALL', ...sortedCountries];
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not load "${_activePlaylist.name}". Check the URL or internet connection.';
        _isLoading = false;
      });
    }
  }

  List<TvChannel> _getFilteredChannels() {
    final query = _searchQuery.trim().toLowerCase();
    final filtered = _allChannels.where((ch) {
      if (_selectedCategory == 'Favorites' && !_favoriteUrls.contains(ch.url)) {
        return false;
      }
      if (_selectedCategory != 'All' &&
          _selectedCategory != 'Favorites' &&
          ch.category != _selectedCategory) {
        return false;
      }
      if (_selectedCountry != 'ALL' && ch.countryCode != _selectedCountry) {
        return false;
      }
      if (query.isNotEmpty && !ch.name.toLowerCase().contains(query)) {
        return false;
      }
      return true;
    }).toList();

    // Only cap the massive unfiltered Global list; show all channels for regional/custom lists or searches
    if (_activePlaylist.id == 'preset_global' &&
        _selectedCountry == 'ALL' &&
        query.isEmpty &&
        filtered.length > 500) {
      return filtered.take(500).toList();
    }
    return filtered;
  }

  void _openPlaylistManagerDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final playlists = _allPlaylists;
            return AlertDialog(
              backgroundColor: const Color(0xFF1C1C1C),
              title: const Row(
                children: [
                  Icon(Icons.playlist_play, color: Color(0xFFE50914), size: 28),
                  SizedBox(width: 8),
                  Text('Playlist Manager', style: TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
              content: SizedBox(
                width: 440,
                height: 400,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TvFocusableCard(
                            autofocus: true,
                            backgroundColor: const Color(0xFFE50914),
                            borderRadius: 10,
                            onTap: () {
                              Navigator.pop(dialogContext);
                              _openAddM3uDialog();
                            },
                            child: const Padding(
                              padding: EdgeInsets.symmetric(vertical: 10),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.add_link, size: 18, color: Colors.white),
                                  SizedBox(width: 6),
                                  Text('Add M3U URL', style: TextStyle(fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TvFocusableCard(
                            backgroundColor: const Color(0xFF2D2D2D),
                            borderRadius: 10,
                            onTap: () {
                              Navigator.pop(dialogContext);
                              _openAddXtreamDialog();
                            },
                            child: const Padding(
                              padding: EdgeInsets.symmetric(vertical: 10),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.vpn_key, size: 18, color: Colors.white),
                                  SizedBox(width: 6),
                                  Text('Add Xtream', style: TextStyle(fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Expanded(
                      child: ListView.separated(
                        itemCount: playlists.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final pl = playlists[index];
                          final isActive = pl.id == _activePlaylist.id;
                          return Row(
                            children: [
                              Expanded(
                                child: TvFocusableCard(
                                  backgroundColor:
                                      isActive ? const Color(0xFFE50914) : const Color(0xFF2A2A2A),
                                  borderRadius: 10,
                                  onTap: () {
                                    Navigator.pop(dialogContext);
                                    _selectPlaylist(pl);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                    child: Row(
                                      children: [
                                        Icon(
                                          isActive ? Icons.check_circle : Icons.tv,
                                          size: 18,
                                          color: Colors.white,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            pl.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (!pl.isPreset) ...[
                                const SizedBox(width: 8),
                                TvFocusableCard(
                                  backgroundColor: const Color(0xFF3A1F1F),
                                  borderRadius: 10,
                                  onTap: () async {
                                    setState(() {
                                      _customPlaylists.removeWhere((p) => p.id == pl.id);
                                    });
                                    await _saveCustomPlaylists();
                                    if (_activePlaylist.id == pl.id) {
                                      await _selectPlaylist(kPresetPlaylists.first);
                                    }
                                    setDialogState(() {});
                                  },
                                  child: const Padding(
                                    padding: EdgeInsets.all(10),
                                    child: Icon(Icons.delete, size: 18, color: Colors.redAccent),
                                  ),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openAddM3uDialog() {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1C1C1C),
          title: const Text('Add Custom M3U URL'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Playlist Name (e.g., My IPTV)',
                    filled: true,
                    fillColor: Color(0xFF2A2A2A),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: urlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'M3U URL (http://...)',
                    filled: true,
                    fillColor: Color(0xFF2A2A2A),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE50914)),
              onPressed: () async {
                final name = nameCtrl.text.trim();
                final url = urlCtrl.text.trim();
                if (url.isEmpty) return;

                final newPl = PlaylistSource(
                  id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                  name: name.isEmpty ? 'Custom M3U' : name,
                  url: url,
                );
                setState(() => _customPlaylists.add(newPl));
                await _saveCustomPlaylists();
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                await _selectPlaylist(newPl);
              },
              child: const Text('Save & Load', style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

  void _openAddXtreamDialog() {
    final nameCtrl = TextEditingController();
    final serverCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1C1C1C),
          title: const Text('Add Xtream Codes Login'),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Playlist Name',
                      filled: true,
                      fillColor: Color(0xFF2A2A2A),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: serverCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Server URL (e.g., http://host:8080)',
                      filled: true,
                      fillColor: Color(0xFF2A2A2A),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: userCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Username',
                      filled: true,
                      fillColor: Color(0xFF2A2A2A),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Password',
                      filled: true,
                      fillColor: Color(0xFF2A2A2A),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE50914)),
              onPressed: () async {
                final rawServer = serverCtrl.text.trim().replaceAll(RegExp(r'/+$'), '');
                final user = Uri.encodeComponent(userCtrl.text.trim());
                final pass = Uri.encodeComponent(passCtrl.text.trim());
                if (rawServer.isEmpty || user.isEmpty || pass.isEmpty) return;

                final m3uUrl = '$rawServer/get.php?username=$user&password=$pass&type=m3u_plus&output=ts';
                final newPl = PlaylistSource(
                  id: 'xtream_${DateTime.now().millisecondsSinceEpoch}',
                  name: nameCtrl.text.trim().isEmpty ? 'Xtream Playlist' : nameCtrl.text.trim(),
                  url: m3uUrl,
                );
                setState(() => _customPlaylists.add(newPl));
                await _saveCustomPlaylists();
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                await _selectPlaylist(newPl);
              },
              child: const Text('Save & Load', style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

  void _openCountryPicker() {
    showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1F1F1F),
          title: const Text('Filter by Country', style: TextStyle(fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: 360,
            height: 400,
            child: ListView.builder(
              itemCount: _availableCountries.length,
              itemBuilder: (context, index) {
                final code = _availableCountries[index];
                final isSelected = code == _selectedCountry;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: TvFocusableCard(
                    autofocus: isSelected,
                    backgroundColor: isSelected ? const Color(0xFFE50914) : const Color(0xFF2B2B2B),
                    borderRadius: 10,
                    onTap: () {
                      setState(() => _selectedCountry = code);
                      Navigator.pop(context);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      child: Row(
                        children: [
                          Text(
                            countryDisplayName(code),
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                          ),
                          const Spacer(),
                          if (code != 'ALL')
                            Text(
                              code,
                              style: const TextStyle(fontSize: 13, color: Colors.white70),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  void _openChannelOptionsDialog(TvChannel channel) {
    final isFav = _favoriteUrls.contains(channel.url);
    showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1F1F1F),
          title: Text(channel.name, maxLines: 2, overflow: TextOverflow.ellipsis),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${channel.category} • ${countryDisplayName(channel.countryCode)} • ${channel.advertisedQuality}',
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
                const SizedBox(height: 16),
                TvFocusableCard(
                  autofocus: true,
                  backgroundColor: const Color(0xFFE50914),
                  borderRadius: 10,
                  onTap: () {
                    Navigator.pop(context);
                    _openPlayer(channel);
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        Icon(Icons.play_arrow, color: Colors.white),
                        SizedBox(width: 10),
                        Text('Play Channel', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TvFocusableCard(
                  backgroundColor: const Color(0xFF2D2D2D),
                  borderRadius: 10,
                  onTap: () async {
                    await _toggleFavorite(channel);
                    if (context.mounted) Navigator.pop(context);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        Icon(
                          isFav ? Icons.star : Icons.star_border,
                          color: const Color(0xFFFFB300),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          isFav ? 'Remove from Favorites' : 'Add to Favorites',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141414),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Stream URL:\n${channel.url}',
                    style: const TextStyle(fontSize: 11, color: Colors.white60),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openPlayer(TvChannel channel) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          channel: channel,
          isFavorite: _favoriteUrls.contains(channel.url),
          onToggleFavorite: () => _toggleFavorite(channel),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final channels = _getFilteredChannels();

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Compact Top Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Row(
                children: [
                  const Icon(Icons.live_tv, color: Color(0xFFE50914), size: 28),
                  const SizedBox(width: 8),
                  const Text(
                    'STREAMBOX',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 16),

                  // Search Bar
                  Expanded(
                    child: SizedBox(
                      height: 42,
                      child: TextField(
                        controller: _searchController,
                        onChanged: (val) => setState(() => _searchQuery = val),
                        style: const TextStyle(fontSize: 15, color: Colors.white),
                        decoration: InputDecoration(
                          hintText: 'Search channels...',
                          hintStyle: const TextStyle(color: Colors.white54),
                          prefixIcon: const Icon(Icons.search, size: 20, color: Colors.white70),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close, size: 18, color: Colors.white70),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: const Color(0xFF262626),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: const BorderSide(color: Colors.white, width: 2),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),

                  // Playlist Manager Button
                  TvFocusableCard(
                    onTap: _openPlaylistManagerDialog,
                    borderRadius: 24,
                    backgroundColor: const Color(0xFF262626),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      child: Row(
                        children: [
                          const Icon(Icons.playlist_play, size: 19, color: Color(0xFFE50914)),
                          const SizedBox(width: 5),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 110),
                            child: Text(
                              _activePlaylist.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Country Filter Button
                  TvFocusableCard(
                    onTap: _openCountryPicker,
                    borderRadius: 24,
                    backgroundColor: _selectedCountry == 'ALL'
                        ? const Color(0xFF262626)
                        : const Color(0xFFE50914),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      child: Row(
                        children: [
                          const Icon(Icons.public, size: 18, color: Colors.white),
                          const SizedBox(width: 5),
                          Text(
                            _selectedCountry == 'ALL' ? 'Country' : _selectedCountry,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Reload Button
                  TvFocusableCard(
                    onTap: _loadPlaylist,
                    borderRadius: 24,
                    child: const Padding(
                      padding: EdgeInsets.all(9),
                      child: Icon(Icons.refresh, color: Colors.white, size: 20),
                    ),
                  ),
                ],
              ),
            ),

            // Compact Category Pills
            SizedBox(
              height: 54,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                scrollDirection: Axis.horizontal,
                itemCount: kCategories.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final cat = kCategories[index];
                  final isSelected = cat.id == _selectedCategory;
                  return TvFocusableCard(
                    autofocus: index == 1,
                    backgroundColor: isSelected ? cat.color : const Color(0xFF242424),
                    borderRadius: 24,
                    onTap: () => setState(() => _selectedCategory = cat.id),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(cat.icon, size: 20, color: Colors.white),
                          const SizedBox(width: 8),
                          Text(
                            cat.title,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

            // Subtitle Row
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
              child: Row(
                children: [
                  Text(
                    '$_selectedCategory (${channels.length})',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Colors.white70,
                    ),
                  ),
                  if (_selectedCountry != 'ALL') ...[
                    const SizedBox(width: 8),
                    Text(
                      '• ${countryDisplayName(_selectedCountry)}',
                      style: const TextStyle(fontSize: 14, color: Color(0xFFE50914)),
                    ),
                  ],
                  const Spacer(),
                  const Text(
                    'Hold Select / Tap ⋮ for options',
                    style: TextStyle(fontSize: 12, color: Colors.white54),
                  ),
                ],
              ),
            ),

            // Channel Grid
            Expanded(
              child: _buildBody(channels),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(List<TvChannel> channels) {
    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Color(0xFFE50914), strokeWidth: 4),
            SizedBox(height: 16),
            Text('Loading live TV channels...', style: TextStyle(fontSize: 17)),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off, size: 52, color: Colors.white54),
            const SizedBox(height: 12),
            Text(_errorMessage!, style: const TextStyle(fontSize: 17), textAlign: TextAlign.center),
            const SizedBox(height: 16),
            TvFocusableCard(
              onTap: _loadPlaylist,
              backgroundColor: const Color(0xFFE50914),
              borderRadius: 10,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                child: Text('Try Again', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      );
    }

    if (channels.isEmpty) {
      return Center(
        child: Text(
          _selectedCategory == 'Favorites'
              ? 'No favorite channels yet.\nOpen any channel or hold Select to add one.'
              : 'No channels match your filter.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 17, color: Colors.white70),
        ),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 175,
        childAspectRatio: 1.18,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: channels.length,
      itemBuilder: (context, index) {
        final channel = channels[index];
        final isFav = _favoriteUrls.contains(channel.url);

        return TvFocusableCard(
          backgroundColor: const Color(0xFF202020),
          borderRadius: 12,
          onTap: () => _openPlayer(channel),
          onLongPress: () => _openChannelOptionsDialog(channel),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Expanded(
                      child: channel.logo.isNotEmpty
                          ? Image.network(
                              channel.logo,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => const Icon(
                                Icons.tv,
                                size: 34,
                                color: Colors.white38,
                              ),
                            )
                          : const Icon(Icons.tv, size: 34, color: Colors.white38),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      channel.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              if (isFav)
                const Positioned(
                  top: 6,
                  left: 6,
                  child: Icon(Icons.star, size: 16, color: Color(0xFFFFB300)),
                ),
              Positioned(
                top: 2,
                right: 2,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _openChannelOptionsDialog(channel),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.more_vert, size: 16, color: Colors.white54),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class TvFocusableCard extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Color backgroundColor;
  final double borderRadius;
  final bool autofocus;

  const TvFocusableCard({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.backgroundColor = const Color(0xFF262626),
    this.borderRadius = 12,
    this.autofocus = false,
  });

  @override
  State<TvFocusableCard> createState() => _TvFocusableCardState();
}

class _TvFocusableCardState extends State<TvFocusableCard> {
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _isFocused ? 1.05 : 1.0,
      duration: const Duration(milliseconds: 120),
      child: Material(
        color: widget.backgroundColor,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        elevation: _isFocused ? 10 : 2,
        child: InkWell(
          autofocus: widget.autofocus,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          onFocusChange: (focused) => setState(() => _isFocused = focused),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.borderRadius),
              border: Border.all(
                color: _isFocused ? Colors.white : Colors.transparent,
                width: 3,
              ),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class PlayerScreen extends StatefulWidget {
  final TvChannel channel;
  final bool isFavorite;
  final Future<void> Function() onToggleFavorite;

  const PlayerScreen({
    super.key,
    required this.channel,
    required this.isFavorite,
    required this.onToggleFavorite,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  VideoPlayerController? _videoController;
  ChewieController? _chewieController;

  late bool _isFavorite;
  String? _error;
  double _playbackSpeed = 1.0;
  String _aspectMode = 'Auto';
  bool _isMuted = false;
  bool _showTopBar = true;

  @override
  void initState() {
    super.initState();
    _isFavorite = widget.isFavorite;
    _initPlayer();
  }

  Future<void> _initPlayer() async {
    setState(() {
      _error = null;
      _chewieController?.dispose();
      _chewieController = null;
      _videoController?.dispose();
      _videoController = null;
    });

    try {
      final videoController = VideoPlayerController.networkUrl(Uri.parse(widget.channel.url));
      _videoController = videoController;
      await videoController.initialize();
      await videoController.setVolume(_isMuted ? 0.0 : 1.0);

      _buildChewieController();
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'This channel is currently offline or unavailable.';
        });
      }
    }
  }

  void _buildChewieController() {
    if (_videoController == null) return;
    _chewieController?.dispose();

    double? customRatio;
    if (_aspectMode == '16:9') {
      customRatio = 16 / 9;
    } else if (_aspectMode == '4:3') {
      customRatio = 4 / 3;
    } else if (_aspectMode == 'Fill' && mounted) {
      final size = MediaQuery.of(context).size;
      if (size.height > 0) customRatio = size.width / size.height;
    }

    _chewieController = ChewieController(
      videoPlayerController: _videoController!,
      autoPlay: true,
      isLive: true,
      aspectRatio: customRatio,
      allowFullScreen: true,
      allowedScreenSleep: false,
      errorBuilder: (context, errorMessage) => _buildErrorView(),
    );
  }

  String _liveResolutionLabel() {
    final size = _videoController?.value.size;
    if (size == null || size.width == 0 || size.height == 0) {
      return widget.channel.advertisedQuality;
    }
    return '${size.width.toInt()}×${size.height.toInt()}';
  }

  Future<void> _setSpeed(double speed) async {
    try {
      await _videoController?.setPlaybackSpeed(speed);
      if (mounted) setState(() => _playbackSpeed = speed);
    } catch (_) {}
  }

  Future<void> _toggleMute() async {
    final nextMuted = !_isMuted;
    await _videoController?.setVolume(nextMuted ? 0.0 : 1.0);
    if (mounted) setState(() => _isMuted = nextMuted);
  }

  void _setAspectMode(String mode) {
    setState(() {
      _aspectMode = mode;
      _buildChewieController();
    });
  }

  void _openStreamToolsMenu() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF1C1C1C),
              title: Row(
                children: [
                  const Icon(Icons.tune, color: Color(0xFFE50914)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.channel.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 400,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _toolActionTile(
                        autofocus: true,
                        icon: _isFavorite ? Icons.star : Icons.star_border,
                        iconColor: const Color(0xFFFFB300),
                        label: _isFavorite ? 'Remove from Favorites' : 'Add to Favorites',
                        onTap: () async {
                          await widget.onToggleFavorite();
                          if (mounted) {
                            setState(() => _isFavorite = !_isFavorite);
                            setDialogState(() {});
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                      _toolActionTile(
                        icon: Icons.info_outline,
                        label: 'Stream Details (${_liveResolutionLabel()})',
                        onTap: () {
                          Navigator.pop(dialogContext);
                          _openStreamDetailsDialog();
                        },
                      ),
                      const SizedBox(height: 8),
                      _toolActionTile(
                        icon: _isMuted ? Icons.volume_off : Icons.volume_up,
                        label: _isMuted ? 'Unmute Audio' : 'Mute Audio',
                        onTap: () async {
                          await _toggleMute();
                          setDialogState(() {});
                        },
                      ),
                      const SizedBox(height: 8),
                      _toolActionTile(
                        icon: Icons.refresh,
                        label: 'Reload Stream',
                        onTap: () {
                          Navigator.pop(dialogContext);
                          _initPlayer();
                        },
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Playback Speed',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white70),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [0.5, 0.75, 1.0, 1.25, 1.5, 2.0].map((speed) {
                          final active = _playbackSpeed == speed;
                          return TvFocusableCard(
                            backgroundColor: active ? const Color(0xFFE50914) : const Color(0xFF2C2C2C),
                            borderRadius: 8,
                            onTap: () async {
                              await _setSpeed(speed);
                              setDialogState(() {});
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              child: Text('${speed}x', style: const TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Screen Size / Aspect Ratio',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white70),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ['Auto', '16:9', '4:3', 'Fill'].map((mode) {
                          final active = _aspectMode == mode;
                          return TvFocusableCard(
                            backgroundColor: active ? const Color(0xFFE50914) : const Color(0xFF2C2C2C),
                            borderRadius: 8,
                            onTap: () {
                              _setAspectMode(mode);
                              setDialogState(() {});
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              child: Text(mode, style: const TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openStreamDetailsDialog() {
    final val = _videoController?.value;
    final size = val?.size;
    final resolution = (size != null && size.width > 0)
        ? '${size.width.toInt()} × ${size.height.toInt()} px'
        : 'Detecting...';
    final ratio = (val != null && val.aspectRatio > 0)
        ? val.aspectRatio.toStringAsFixed(2)
        : 'Unknown';

    showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: const Color(0xFF1C1C1C),
          title: const Text('Stream Details'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _detailRow('Channel', widget.channel.name),
                _detailRow('Live Resolution', resolution),
                _detailRow('Aspect Ratio', ratio),
                _detailRow('Playback Speed', '${_playbackSpeed}x'),
                _detailRow('Category', widget.channel.category),
                _detailRow('Country', countryDisplayName(widget.channel.countryCode)),
                _detailRow('Buffering', (val?.isBuffering ?? false) ? 'Yes' : 'No'),
                const SizedBox(height: 10),
                const Text('Stream URL:', style: TextStyle(fontSize: 12, color: Colors.white54)),
                const SizedBox(height: 4),
                Text(widget.channel.url, style: const TextStyle(fontSize: 12, color: Colors.white70)),
              ],
            ),
          ),
          actions: [
            TvFocusableCard(
              autofocus: true,
              backgroundColor: const Color(0xFFE50914),
              borderRadius: 8,
              onTap: () => Navigator.pop(context),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                child: Text('Close', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(label, style: const TextStyle(color: Colors.white54, fontSize: 14)),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _toolActionTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color iconColor = Colors.white,
    bool autofocus = false,
  }) {
    return TvFocusableCard(
      autofocus: autofocus,
      backgroundColor: const Color(0xFF2A2A2A),
      borderRadius: 10,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _chewieController?.dispose();
    _videoController?.dispose();
    super.dispose();
  }

  Widget _buildErrorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Color(0xFFE50914), size: 56),
            const SizedBox(height: 14),
            Text(
              _error ?? 'Stream could not be played.',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TvFocusableCard(
                  autofocus: true,
                  backgroundColor: const Color(0xFFE50914),
                  onTap: () => Navigator.pop(context),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                    child: Text('Go Back', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 12),
                TvFocusableCard(
                  backgroundColor: const Color(0xFF2D2D2D),
                  onTap: _initPlayer,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                    child: Text('Retry', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: _error != null
                ? _buildErrorView()
                : _chewieController != null
                    ? Chewie(controller: _chewieController!)
                    : Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CircularProgressIndicator(color: Color(0xFFE50914), strokeWidth: 4),
                            const SizedBox(height: 18),
                            Text(
                              'Tuning in to ${widget.channel.name}...',
                              style: const TextStyle(fontSize: 19),
                            ),
                          ],
                        ),
                      ),
          ),

          if (_showTopBar)
            Positioned(
              top: 14,
              left: 16,
              right: 16,
              child: SafeArea(
                child: Row(
                  children: [
                    TvFocusableCard(
                      backgroundColor: const Color(0xB3000000),
                      borderRadius: 24,
                      onTap: () => Navigator.pop(context),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: Row(
                          children: [
                            Icon(Icons.arrow_back, size: 18, color: Colors.white),
                            SizedBox(width: 6),
                            Text('Back', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0x99000000),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                widget.channel.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE50914),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                _liveResolutionLabel(),
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    TvFocusableCard(
                      backgroundColor: const Color(0xB3000000),
                      borderRadius: 24,
                      onTap: () async {
                        await widget.onToggleFavorite();
                        if (mounted) setState(() => _isFavorite = !_isFavorite);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(9),
                        child: Icon(
                          _isFavorite ? Icons.star : Icons.star_border,
                          size: 20,
                          color: const Color(0xFFFFB300),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TvFocusableCard(
                      backgroundColor: const Color(0xB3000000),
                      borderRadius: 24,
                      onTap: _openStreamToolsMenu,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        child: Row(
                          children: [
                            Icon(Icons.tune, size: 18, color: Colors.white),
                            SizedBox(width: 6),
                            Text('Tools', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TvFocusableCard(
                      backgroundColor: const Color(0xB3000000),
                      borderRadius: 24,
                      onTap: () => setState(() => _showTopBar = false),
                      child: const Padding(
                        padding: EdgeInsets.all(9),
                        child: Icon(Icons.visibility_off, size: 18, color: Colors.white70),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Positioned(
              top: 14,
              right: 16,
              child: SafeArea(
                child: TvFocusableCard(
                  backgroundColor: const Color(0x88000000),
                  borderRadius: 20,
                  onTap: () => setState(() => _showTopBar = true),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Row(
                      children: [
                        Icon(Icons.tune, size: 16, color: Colors.white),
                        SizedBox(width: 6),
                        Text('Tools', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
