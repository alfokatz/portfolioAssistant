import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

/// El reproductor oficial de YouTube (IFrame Player API) dentro de la app.
///
/// Políticas de YouTube: controles y marca visibles (no se ocultan ni se
/// tapan), sin bloquear anuncios ni tocar el contenido, y se manda el
/// `origin` / `widget_referrer` del embebedor (lo que pide YouTube para no
/// devolver el error 153 en las WebView de Android).
///
/// Cualquier error del reproductor (video no embebible, borrado, 153…) llama
/// a [onError] con el motivo (para `news_video_failed`) y la hoja cae al
/// enlace "Ver en YouTube". Falta confirmar en
/// un Android real que no aparezca el 153 con este `origin`.
class YoutubeIframePlayer extends StatefulWidget {
  const YoutubeIframePlayer({
    super.key,
    required this.videoId,
    required this.language,
    required this.onError,
  });

  final String videoId;

  /// `es` | `en`: idioma de la interfaz y de los subtítulos del reproductor.
  final String language;

  /// El motivo: `player:<error>(<código>)` (el estado del reproductor; 152 y
  /// 153 llegan como `unknown(-1)`) o `load:<código>:<tipo>` (el WebView).
  final ValueChanged<String> onError;

  static String playerReason(YoutubeError e) => 'player:${e.name}(${e.code})';

  static String loadReason(YoutubeWebResourceError e) =>
      'load:${e.errorCode}:${e.errorType?.name ?? 'none'}';

  /// El embebedor: un identificador https de la app, como pide YouTube para
  /// las WebView. La 6.x lo usa como `baseUrl` del documento, así el iframe
  /// manda ese Referer; con el host de YouTube (como en la 5.x) iOS
  /// devolvía los errores 152/153 (`unknown(-1)` en `news_video_failed`).
  static const origin = 'https://com.portyassistant.app';

  /// Si un error de carga del WebView significa que el video no se puede
  /// ver. Solo el documento principal: en iOS el WebView reporta como
  /// errores los recursos secundarios del reproductor (publicidad, métricas)
  /// y los pedidos cancelados (-999), y tratarlos como falla mandaba todos
  /// los videos a "Ver en YouTube". Los errores del video en sí (no
  /// embebible, borrado) llegan por el estado del reproductor.
  static bool isFatalLoadError(YoutubeWebResourceError error) =>
      error.isForMainFrame == true && error.errorCode != -999;

  @override
  State<YoutubeIframePlayer> createState() => _YoutubeIframePlayerState();
}

class _YoutubeIframePlayerState extends State<YoutubeIframePlayer> {
  late final YoutubePlayerController _controller;
  var _failed = false;

  void _fail(String reason) {
    if (_failed) return;
    _failed = true;
    if (mounted) widget.onError(reason);
  }

  @override
  void initState() {
    super.initState();
    _controller = YoutubePlayerController(
      params: YoutubePlayerParams(
        origin: YoutubeIframePlayer.origin,
        showControls: true,
        showFullscreenButton: true,
        interfaceLanguage: widget.language,
        captionLanguage: widget.language,
        strictRelatedVideos: true,
      ),
      onWebResourceError: (error) {
        if (YoutubeIframePlayer.isFatalLoadError(error)) {
          _fail(YoutubeIframePlayer.loadReason(error));
        }
      },
    );
    _controller.cueVideoById(videoId: widget.videoId);
    _controller.listen((value) {
      if (value.error != YoutubeError.none) {
        _fail(YoutubeIframePlayer.playerReason(value.error));
      }
    });
  }

  @override
  void dispose() {
    _controller.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => YoutubePlayer(
    controller: _controller,
    aspectRatio: 16 / 9,
    enableFullScreenOnVerticalDrag: false,
  );
}
