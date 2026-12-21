import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:string_similarity/string_similarity.dart';

import 'update_service.dart';

void main() {
  runApp(const BeatThatApp());
}

class BeatThatApp extends StatelessWidget {
  const BeatThatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Beat That',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF176B58),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: const EscanerPage(),
    );
  }
}

class Carta {
  const Carta({
    required this.id,
    required this.categoria,
    required this.titulo,
    required this.textoEn,
    required this.textoFr,
    required this.textoEs,
  });

  factory Carta.fromJson(Map<String, dynamic> json) {
    return Carta(
      id: json['id'] as String,
      categoria: json['categoria'] as String,
      titulo: json['titulo_es'] as String,
      textoEn: json['texto_en'] as String,
      textoFr: json['texto_fr'] as String,
      textoEs: json['texto_es'] as String,
    );
  }

  final String id;
  final String categoria;
  final String titulo;
  final String textoEn;
  final String textoFr;
  final String textoEs;
}

Carta? buscarCarta(String texto, List<Carta> cartas) {
  final leido = _normalizar(texto);
  if (leido.length < 8) return null;

  Carta? mejorCarta;
  var mejorPuntuacion = 0.0;

  for (final carta in cartas) {
    for (final original in [carta.textoEn, carta.textoFr]) {
      final objetivo = _normalizar(original);
      var puntuacion = leido.similarityTo(objetivo);
      final palabrasLeidas = leido.split(' ');
      final palabrasObjetivo = objetivo.split(' ');
      final minimo = (palabrasObjetivo.length - 2).clamp(
        1,
        palabrasObjetivo.length,
      );
      final maximo = (palabrasObjetivo.length + 2).clamp(
        1,
        palabrasLeidas.length,
      );

      for (var cantidad = minimo; cantidad <= maximo; cantidad++) {
        if (cantidad > palabrasLeidas.length) continue;
        for (
          var inicio = 0;
          inicio + cantidad <= palabrasLeidas.length;
          inicio++
        ) {
          final fragmento = palabrasLeidas
              .skip(inicio)
              .take(cantidad)
              .join(' ');
          puntuacion = puntuacion < fragmento.similarityTo(objetivo)
              ? fragmento.similarityTo(objetivo)
              : puntuacion;
        }
      }

      if (puntuacion > mejorPuntuacion) {
        mejorPuntuacion = puntuacion;
        mejorCarta = carta;
      }
    }
  }

  return mejorPuntuacion >= 0.34 ? mejorCarta : null;
}

String _normalizar(String texto) {
  return texto
      .toLowerCase()
      .replaceAll(RegExp('[áàäâ]'), 'a')
      .replaceAll(RegExp('[éèëê]'), 'e')
      .replaceAll(RegExp('[íìïî]'), 'i')
      .replaceAll(RegExp('[óòöô]'), 'o')
      .replaceAll(RegExp('[úùüû]'), 'u')
      .replaceAll('ç', 'c')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
}

class EscanerPage extends StatefulWidget {
  const EscanerPage({super.key});

  @override
  State<EscanerPage> createState() => _EscanerPageState();
}

class _EscanerPageState extends State<EscanerPage> with WidgetsBindingObserver {
  final TextRecognizer _recognizer = TextRecognizer(
    script: TextRecognitionScript.latin,
  );
  final UpdateService _updateService = UpdateService();
  final List<Carta> _cartas = [];
  CameraController? _camera;
  Carta? _cartaEncontrada;
  String? _error;
  bool _cargando = true;
  bool _escaneando = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_cargarCartasEIniciarCamara());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_comprobarActualizacion());
    });
  }

  Future<void> _comprobarActualizacion() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;

    try {
      final instalada = await PackageInfo.fromPlatform();
      final release = await _updateService.fetchLatestRelease();
      if (!mounted ||
          release == null ||
          !UpdateService.isNewerVersion(release.version, instalada.version)) {
        return;
      }

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) =>
            UpdateDialog(release: release, updateService: _updateService),
      );
    } on PlatformException {
      // La comprobación de actualización no debe impedir el uso sin conexión.
    }
  }

  Future<void> _cargarCartasEIniciarCamara() async {
    try {
      final json = await rootBundle.loadString('assets/cartas.json');
      final lista = jsonDecode(json) as List<dynamic>;
      _cartas
        ..clear()
        ..addAll(
          lista.map(
            (elemento) => Carta.fromJson(elemento as Map<String, dynamic>),
          ),
        );
      await _iniciarCamara();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudo preparar el escáner. Inténtalo de nuevo.';
        _cargando = false;
      });
    }
  }

  Future<void> _iniciarCamara() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      setState(() {
        _error = 'El escáner está disponible en teléfonos Android y iPhone.';
        _cargando = false;
      });
      return;
    }

    try {
      final camaras = await availableCameras();
      if (camaras.isEmpty) {
        throw StateError('No se encontró ninguna cámara.');
      }
      final trasera = camaras.where(
        (camera) => camera.lensDirection == CameraLensDirection.back,
      );
      final seleccionada = trasera.isNotEmpty ? trasera.first : camaras.first;
      final controller = CameraController(
        seleccionada,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isIOS
            ? ImageFormatGroup.bgra8888
            : ImageFormatGroup.yuv420,
      );
      await controller.initialize();
      _camera = controller;
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _error = null;
        _cargando = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudo iniciar la cámara. Revisa el permiso e inténtalo de nuevo.';
        _cargando = false;
      });
    }
  }

  Future<void> _solicitarEscaneo() async {
    final camera = _camera;
    if (_escaneando || camera == null || !camera.value.isInitialized) return;

    setState(() {
      _escaneando = true;
      _error = null;
    });

    XFile? foto;
    try {
      foto = await camera.takePicture();
      final resultado = await _recognizer.processImage(
        InputImage.fromFilePath(foto.path),
      );
      if (!mounted) return;
      final carta = buscarCarta(resultado.text, _cartas);
      if (carta != null) {
        setState(() {
          _cartaEncontrada = carta;
          _error = null;
        });
      } else {
        setState(() {
          _error =
              'No se encontró la carta. Enfoca el texto e inténtalo de nuevo.';
        });
      }
    } on CameraException {
      if (mounted) {
        setState(() {
          _error = 'No se pudo capturar la carta. Inténtalo de nuevo.';
        });
      }
    } on PlatformException {
      if (mounted) {
        setState(() {
          _error = 'No se pudo leer la carta. Inténtalo de nuevo.';
        });
      }
    } on FileSystemException {
      if (mounted) {
        setState(() {
          _error = 'No se pudo procesar la foto. Inténtalo de nuevo.';
        });
      }
    } on Exception {
      if (mounted) {
        setState(() {
          _error = 'No se pudo leer la carta. Inténtalo de nuevo.';
        });
      }
    } finally {
      if (foto != null) {
        try {
          await File(foto.path).delete();
        } on FileSystemException {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('No se pudo eliminar la foto temporal.'),
              ),
            );
          }
        }
      }
      if (mounted) {
        setState(() {
          _escaneando = false;
        });
      }
    }
  }

  Future<void> _escanearOtra() async {
    setState(() {
      _cartaEncontrada = null;
      _error = null;
    });
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized) {
      await _iniciarCamara();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final camera = _camera;
    if (camera == null) return;

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _camera = null;
      unawaited(camera.dispose());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_iniciarCamara());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final camera = _camera;
    if (camera != null) unawaited(camera.dispose());
    unawaited(_recognizer.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final carta = _cartaEncontrada;
    if (carta != null) return _construirResultado(carta);
    return _construirEscaner();
  }

  Widget _construirEscaner() {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F4),
      appBar: AppBar(
        title: const Text('Beat That'),
        centerTitle: true,
        backgroundColor: const Color(0xFFF4F6F4),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            children: [
              const Text(
                'Apunta a una carta en inglés o francés',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 18),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Container(
                    width: double.infinity,
                    color: const Color(0xFF17211F),
                    child: _construirVistaCamara(),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed:
                      _camera?.value.isInitialized == true && !_escaneando
                      ? _solicitarEscaneo
                      : null,
                  icon: _escaneando
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.document_scanner_outlined),
                  label: Text(_escaneando ? 'Leyendo...' : 'Escanear'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    textStyle: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _construirVistaCamara() {
    final camera = _camera;
    if (camera != null && camera.value.isInitialized) {
      return CameraPreview(camera);
    }
    return Center(
      child: _cargando
          ? const CircularProgressIndicator(color: Colors.white)
          : const Icon(
              Icons.photo_camera_outlined,
              color: Colors.white70,
              size: 56,
            ),
    );
  }

  Widget _construirResultado(Carta carta) {
    return Scaffold(
      backgroundColor: const Color(0xFF176B58),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    carta.categoria.toUpperCase(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFD8F3E9),
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    carta.titulo,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    carta.textoEs,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 44),
                  FilledButton(
                    onPressed: _escanearOtra,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF176B58),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: const Text('Escanear otra carta'),
                  ),
                  TextButton(
                    onPressed: _escanearOtra,
                    child: const Text(
                      'Cerrar',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class UpdateDialog extends StatefulWidget {
  const UpdateDialog({
    required this.release,
    required this.updateService,
    super.key,
  });

  final AppRelease release;
  final UpdateService updateService;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  bool _descargando = false;
  double? _progreso;
  String? _error;

  Future<void> _actualizarAhora() async {
    setState(() {
      _descargando = true;
      _progreso = null;
      _error = null;
    });

    try {
      final ruta = await widget.updateService.downloadApk(
        widget.release,
        onProgress: (recibido, total) {
          if (!mounted) return;
          setState(() {
            _progreso = total > 0
                ? (recibido / total).clamp(0.0, 1.0).toDouble()
                : null;
          });
        },
      );
      if (!mounted) return;

      final resultado = await OpenFilex.open(
        ruta,
        type: 'application/vnd.android.package-archive',
      );
      if (!mounted) return;
      if (resultado.type == ResultType.done) {
        Navigator.of(context).pop();
      } else {
        setState(() {
          _error = 'No se pudo abrir el instalador. Revisa el permiso para instalar apps en Android.';
        });
      }
    } on DioException {
      if (mounted) {
        setState(() {
          _error =
              'No se pudo descargar la actualización. Inténtalo más tarde.';
        });
      }
    } on FileSystemException {
      if (mounted) {
        setState(() {
          _error = 'No se pudo guardar el archivo de actualización.';
        });
      }
    } on FormatException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message.toString();
        });
      }
    } on PlatformException {
      if (mounted) {
        setState(() {
          _error = 'Android no pudo abrir el instalador de la actualización.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _descargando = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_descargando,
      child: AlertDialog(
        title: const Text('Nueva versión disponible'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Beat That ${widget.release.version} ya está disponible.'),
            if (_descargando) ...[
              const SizedBox(height: 20),
              LinearProgressIndicator(value: _progreso),
              const SizedBox(height: 8),
              Text(
                _progreso == null
                    ? 'Descargando actualización...'
                    : 'Descargando ${(100 * _progreso!).round()} %',
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
        actions: [
          if (!_descargando)
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Más tarde'),
            ),
          FilledButton(
            onPressed: _descargando ? null : _actualizarAhora,
            child: Text(_descargando ? 'Descargando...' : 'Actualizar ahora'),
          ),
        ],
      ),
    );
  }
}
