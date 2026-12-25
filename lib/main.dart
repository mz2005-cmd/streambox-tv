import 'package:chewie/chewie.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';

const String kPlaylistUrl = 'https://iptv-org.github.io/iptv/index.m3u';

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
    // Maps the Firestick remote's center "Select" button to standard click actions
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

// Data model for a single TV channel
class TvChannel {
  final String name;
  final String url;
  final String logo;
  final String category;

  const TvChannel({
    required this.name,
    required this.url,
    required this.logo,
    required this.category,
  });
}

// Category visual configuration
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
  CategoryInfo(id: 'Kids', title: 'Kids', icon: Icons.child_care, color: Color(0xFFFF9800)),
  CategoryInfo(id: 'Movies', title: 'Movies', icon: Icons.movie, color: Color(0xFFE50914)),
  CategoryInfo(id: 'Sports', title: 'Sports', icon: Icons.sports_soccer, color: Color(0xFF4CAF50)),
  CategoryInfo(id: 'News', title: 'News', icon: Icons.newspaper, color: Color(0xFF2196F3)),
  CategoryInfo(id: 'Music', title: 'Music', icon: Icons.music_note, color: Color(0xFF9C27B0)),
  CategoryInfo(id: 'Entertainment', title: 'Entertainment', icon: Icons.tv, color: Color(0xFF00BCD4)),
];

// Parses the large M3U text file on a background thread so the TV UI stays smooth
Map<String, List<TvChannel>> parseM3uPlaylist(String rawText) {
  final Map<String, List<TvChannel>> grouped = {
    for (final cat in kCategories) cat.id: <TvChannel>[],
  };

  final lines = rawText.split('\n');
  final logoRegex = RegExp(r'tvg-logo="([^"]*)"');
  final groupRegex = RegExp(r'group-title="([^"]*)"');

  String? currentName;
  String currentLogo = '';
  String currentGroup = '';

  for (final rawLine in lines) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;

    if (line.startsWith('#EXTINF')) {
      currentLogo = logoRegex.firstMatch(line)?.group(1) ?? '';
      currentGroup = (groupRegex.firstMatch(line)?.group(1) ?? '').toLowerCase();
      final commaIndex = line.lastIndexOf(',');
      currentName = commaIndex != -1 ? line.substring(commaIndex + 1).trim() : 'Unknown Channel';
    } else if (!line.startsWith('#') && currentName != null) {
      final matchedCategory = _mapGroupToCategory(currentGroup);
      if (matchedCategory != null && grouped[matchedCategory]!.length < 150) {
        grouped[matchedCategory]!.add(
          TvChannel(
            name: currentName,
            url: line,
            logo: currentLogo,
            category: matchedCategory,
          ),
        );
      }
      currentName = null;
    }
  }
  return grouped;
}

String? _mapGroupToCategory(String rawGroup) {
  if (rawGroup.contains('kid') || rawGroup.contains('animation') || rawGroup.contains('cartoon')) {
    return 'Kids';
  }
  if (rawGroup.contains('movie') || rawGroup.contains('cinema') || rawGroup.contains('film')) {
    return 'Movies';
  }
  if (rawGroup.contains('sport')) {
    return 'Sports';
  }
  if (rawGroup.contains('news')) {
    return 'News';
  }
  if (rawGroup.contains('music')) {
    return 'Music';
  }
  if (rawGroup.contains('entertainment') ||
      rawGroup.contains('general') ||
      rawGroup.contains('family') ||
      rawGroup.contains('comedy')) {
    return 'Entertainment';
  }
  return null;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Map<String, List<TvChannel>> _channelsByCategory = {};
  String _selectedCategory = 'Kids';
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadPlaylist();
  }

  Future<void> _loadPlaylist() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final response = await http.get(Uri.parse(kPlaylistUrl)).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        throw Exception('Server returned code ${response.statusCode}');
      }
      final parsed = await compute(parseM3uPlaylist, response.body);
      if (!mounted) return;
      setState(() {
        _channelsByCategory = parsed;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not load TV channels. Please check your internet connection.';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final channels = _channelsByCategory[_selectedCategory] ?? [];

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Header
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 20, 28, 12),
              child: Row(
                children: [
                  const Icon(Icons.live_tv, color: Color(0xFFE50914), size: 36),
                  const SizedBox(width: 12),
                  const Text(
                    'STREAMBOX TV',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.5,
                      color: Colors.white,
                    ),
                  ),
                  const Spacer(),
                  TvFocusableCard(
                    onTap: _loadPlaylist,
                    borderRadius: 30,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      child: Row(
                        children: [
                          Icon(Icons.refresh, color: Colors.white, size: 22),
                          SizedBox(width: 8),
                          Text('Reload', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Large Category Bar (Elder & Kid Friendly)
            SizedBox(
              height: 112,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 8),
                scrollDirection: Axis.horizontal,
                itemCount: kCategories.length,
                separatorBuilder: (_, __) => const SizedBox(width: 16),
                itemBuilder: (context, index) {
                  final cat = kCategories[index];
                  final isSelected = cat.id == _selectedCategory;
                  return TvFocusableCard(
                    autofocus: index == 0,
                    backgroundColor: isSelected ? cat.color : const Color(0xFF262626),
                    borderRadius: 16,
                    onTap: () => setState(() => _selectedCategory = cat.id),
                    child: SizedBox(
                      width: 165,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(cat.icon, size: 40, color: Colors.white),
                          const SizedBox(height: 8),
                          Text(
                            cat.title,
                            style: const TextStyle(
                              fontSize: 18,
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

            // Section Title
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 12, 28, 8),
              child: Text(
                '$_selectedCategory Channels (${channels.length})',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Colors.white70,
                ),
              ),
            ),

            // Main Channel Grid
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
            CircularProgressIndicator(color: Color(0xFFE50914), strokeWidth: 5),
            SizedBox(height: 20),
            Text('Loading live TV channels...', style: TextStyle(fontSize: 20)),
          ],
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off, size: 64, color: Colors.white54),
            const SizedBox(height: 16),
            Text(_errorMessage!, style: const TextStyle(fontSize: 20), textAlign: TextAlign.center),
            const SizedBox(height: 20),
            TvFocusableCard(
              onTap: _loadPlaylist,
              backgroundColor: const Color(0xFFE50914),
              borderRadius: 12,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                child: Text('Try Again', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      );
    }

    if (channels.isEmpty) {
      return const Center(
        child: Text('No channels found in this category.', style: TextStyle(fontSize: 20)),
      );
    }

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 28),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 230,
        childAspectRatio: 1.25,
        crossAxisSpacing: 18,
        mainAxisSpacing: 18,
      ),
      itemCount: channels.length,
      itemBuilder: (context, index) {
        final channel = channels[index];
        return TvFocusableCard(
          backgroundColor: const Color(0xFF222222),
          borderRadius: 14,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => PlayerScreen(channel: channel)),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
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
                            size: 52,
                            color: Colors.white38,
                          ),
                        )
                      : const Icon(Icons.tv, size: 52, color: Colors.white38),
                ),
                const SizedBox(height: 10),
                Text(
                  channel.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// Reusable TV Remote Focus Card (scales up and glows bright white when highlighted)
class TvFocusableCard extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final Color backgroundColor;
  final double borderRadius;
  final bool autofocus;

  const TvFocusableCard({
    super.key,
    required this.child,
    required this.onTap,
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
      scale: _isFocused ? 1.07 : 1.0,
      duration: const Duration(milliseconds: 140),
      child: Material(
        color: widget.backgroundColor,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        elevation: _isFocused ? 12 : 2,
        child: InkWell(
          autofocus: widget.autofocus,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          onFocusChange: (focused) => setState(() => _isFocused = focused),
          onTap: widget.onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.borderRadius),
              border: Border.all(
                color: _isFocused ? Colors.white : Colors.transparent,
                width: 4,
              ),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

// Full-Screen Live Video Player
class PlayerScreen extends StatefulWidget {
  final TvChannel channel;

  const PlayerScreen({super.key, required this.channel});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  VideoPlayerController? _videoController;
  ChewieController? _chewieController;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initPlayer();
  }

  Future<void> _initPlayer() async {
    try {
      final videoController = VideoPlayerController.networkUrl(Uri.parse(widget.channel.url));
      _videoController = videoController;
      await videoController.initialize();

      _chewieController = ChewieController(
        videoPlayerController: videoController,
        autoPlay: true,
        isLive: true,
        allowFullScreen: true,
        allowedScreenSleep: false,
        errorBuilder: (context, errorMessage) => _buildErrorView(),
      );

      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'This channel is currently offline or unavailable.';
        });
      }
    }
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
            const Icon(Icons.error_outline, color: Color(0xFFE50914), size: 64),
            const SizedBox(height: 16),
            Text(
              _error ?? 'Stream could not be played.',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            const Text(
              'Press the Back button on your remote to pick another channel.',
              style: TextStyle(fontSize: 18, color: Colors.white70),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            TvFocusableCard(
              autofocus: true,
              backgroundColor: const Color(0xFFE50914),
              onTap: () => Navigator.pop(context),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                child: Text('Go Back', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              ),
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
      body: _error != null
          ? _buildErrorView()
          : _chewieController != null
              ? Chewie(controller: _chewieController!)
              : Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(color: Color(0xFFE50914), strokeWidth: 5),
                      const SizedBox(height: 20),
                      Text(
                        'Tuning in to ${widget.channel.name}...',
                        style: const TextStyle(fontSize: 22),
                      ),
                    ],
                  ),
                ),
    );
  }
}
