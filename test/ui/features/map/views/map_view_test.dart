import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:reciclai_mobile/data/models/comuna.dart';
import 'package:reciclai_mobile/data/models/material.dart' as modelo_material;
import 'package:reciclai_mobile/data/models/points_nearby_result.dart';
import 'package:reciclai_mobile/data/models/recycling_point.dart';
import 'package:reciclai_mobile/data/models/servicio_retiro.dart';
import 'package:reciclai_mobile/data/reciclai_api_exception.dart';
import 'package:reciclai_mobile/domain/location_permission_status.dart';
import 'package:reciclai_mobile/ui/core/spacing.dart';
import 'package:reciclai_mobile/ui/core/theme.dart';
import 'package:reciclai_mobile/ui/features/camion_reciclaje/view_models/camion_reciclaje_view_model.dart';
import 'package:reciclai_mobile/ui/features/map/view_models/map_state.dart';
import 'package:reciclai_mobile/ui/features/map/view_models/map_view_model.dart';
import 'package:reciclai_mobile/ui/features/map/views/comuna_selector.dart';
import 'package:reciclai_mobile/ui/features/map/views/map_view.dart';
import 'package:reciclai_mobile/ui/features/notificaciones/view_models/notificaciones_view_model.dart';
import 'package:reciclai_mobile/ui/features/tour/views/tour_overlay.dart';
import 'package:reciclai_mobile/ui/features/tour/views/tour_trigger_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../fakes.dart';

const _laFlorida = Comuna(
  id: 'la-florida',
  nombre: 'La Florida',
  region: 'Metropolitana',
  centro: LatLng(-33.50, -70.60),
);

RecyclingPoint _punto() {
  return RecyclingPoint(
    id: '1',
    nombre: 'Punto Limpio',
    direccion: 'Av. Siempre Viva 123',
    ubicacion: const LatLng(-33.52, -70.60),
    tipo: 'punto_limpio',
    materiales: const ['plastico'],
    horario: 'Lun-Vie 9:00-18:00',
    esEmpresa: false,
    sitioWeb: null,
    confianza: 'media',
  );
}

const _sanJoaquin = Comuna(
  id: '13129',
  nombre: 'San Joaquín',
  region: 'Metropolitana',
  centro: LatLng(-33.495, -70.63),
);

/// Registra con que argumentos se abrio el camion.
class _CamionEspia extends CamionReciclajeViewModel {
  _CamionEspia(ApiClientFalso apiClient) : super(apiClient: apiClient);

  String? comunaIdAbierta;
  LatLng? ubicacionAbierta;

  @override
  Future<void> abrir({String? comunaId, LatLng? ubicacion}) {
    comunaIdAbierta = comunaId;
    ubicacionAbierta = ubicacion;
    return super.abrir(comunaId: comunaId, ubicacion: ubicacion);
  }
}

/// Responde el servicio solo para San Joaquín; cualquier otra comuna (o una
/// ubicacion) da 404.
class _ApiCamionSoloSanJoaquin extends ApiClientFalso {
  _ApiCamionSoloSanJoaquin() : super(servicioRetiro: _servicioSanJoaquin());

  @override
  Future<ServicioRetiro?> obtenerServicioRetiro({String? comunaId, LatLng? ubicacion}) async {
    final servicio = await super.obtenerServicioRetiro(comunaId: comunaId, ubicacion: ubicacion);
    return comunaId == _sanJoaquin.id ? servicio : null;
  }
}

/// Como `_ApiCamionSoloSanJoaquin`, pero la respuesta de San Joaquín queda
/// pendiente hasta que el test complete `sanJoaquin`.
class _ApiCamionSanJoaquinPendiente extends ApiClientFalso {
  final sanJoaquin = Completer<ServicioRetiro?>();

  @override
  Future<ServicioRetiro?> obtenerServicioRetiro({String? comunaId, LatLng? ubicacion}) {
    if (comunaId == _sanJoaquin.id) return sanJoaquin.future;
    return super.obtenerServicioRetiro(comunaId: comunaId, ubicacion: ubicacion);
  }
}

/// Una sola zona, de lunes, con un poligono chico dentro de San Joaquín.
ServicioRetiro _servicioSanJoaquin() => ServicioRetiro(
  comunaId: '13129',
  comunaNombre: 'San Joaquín',
  horario: 'Saca tu reciclaje desde las 8:00',
  materiales: const ['Papel y cartón'],
  fuenteNombre: 'Municipalidad de San Joaquín',
  actualizado: DateTime(2026, 11, 16),
  zonaActualId: '13129-t1',
  zonas: const [
    ZonaRetiro(
      id: '13129-t1',
      nombre: 'Territorio 1',
      dias: ['lunes'],
      calles: [CalleZona(nombre: 'Santa Rosa', referencia: 'Límite poniente')],
      poligonos: [
        [
          LatLng(-33.49, -70.64),
          LatLng(-33.49, -70.62),
          LatLng(-33.50, -70.62),
          LatLng(-33.50, -70.64),
        ],
      ],
    ),
  ],
);

/// Como `_servicioSanJoaquin`, con dos calles: la primera con su tramo de
/// calle y la segunda sin tramo (OSM no la encontro).
ServicioRetiro _servicioConTramos() {
  final base = _servicioSanJoaquin();
  final zona = base.zonas.single;
  return ServicioRetiro(
    comunaId: base.comunaId,
    comunaNombre: base.comunaNombre,
    horario: base.horario,
    materiales: base.materiales,
    fuenteNombre: base.fuenteNombre,
    actualizado: base.actualizado,
    zonaActualId: base.zonaActualId,
    zonas: [
      ZonaRetiro(
        id: zona.id,
        nombre: zona.nombre,
        dias: zona.dias,
        poligonos: zona.poligonos,
        calles: const [
          CalleZona(
            nombre: 'Santa Rosa',
            referencia: 'Límite poniente',
            tramo: [LatLng(-33.49, -70.64), LatLng(-33.50, -70.64)],
          ),
          CalleZona(nombre: 'Lo Ovalle', referencia: 'Límite sur'),
        ],
      ),
    ],
  );
}

/// Rectangulo de la zona de San Joaquín: perimetro 0.06 grados, que empieza
/// en la esquina noroeste y avanza hacia el este.
const _anilloSanJoaquin = [
  LatLng(-33.49, -70.64),
  LatLng(-33.49, -70.62),
  LatLng(-33.50, -70.62),
  LatLng(-33.50, -70.64),
];

/// Zona de San Joaquín con dos calles en fracciones conocidas del perimetro:
/// la 1 casi al inicio (~3 %) y la 2 a tres cuartos (75 %).
ServicioRetiro _servicioConCallesEnElBorde() {
  final base = _servicioSanJoaquin();
  return ServicioRetiro(
    comunaId: base.comunaId,
    comunaNombre: base.comunaNombre,
    horario: base.horario,
    materiales: base.materiales,
    fuenteNombre: base.fuenteNombre,
    actualizado: base.actualizado,
    zonaActualId: base.zonaActualId,
    zonas: const [
      ZonaRetiro(
        id: '13129-t1',
        nombre: 'Territorio 1',
        dias: ['lunes'],
        poligonos: [_anilloSanJoaquin],
        calles: [
          CalleZona(
            nombre: 'Departamental',
            referencia: 'Límite norte',
            tramo: [LatLng(-33.49, -70.639), LatLng(-33.49, -70.637)],
          ),
          CalleZona(
            nombre: 'Lo Ovalle',
            referencia: 'Límite sur',
            tramo: [LatLng(-33.50, -70.634), LatLng(-33.50, -70.636)],
          ),
        ],
      ),
    ],
  );
}

/// Dos zonas: la del usuario el lunes y otra, mas al sur, el martes.
ServicioRetiro _servicioConDosDias() {
  final base = _servicioSanJoaquin();
  return ServicioRetiro(
    comunaId: base.comunaId,
    comunaNombre: base.comunaNombre,
    horario: base.horario,
    materiales: base.materiales,
    fuenteNombre: base.fuenteNombre,
    actualizado: base.actualizado,
    zonaActualId: base.zonaActualId,
    zonas: [
      base.zonas.single,
      const ZonaRetiro(
        id: '13129-t2',
        nombre: 'Territorio 2',
        dias: ['martes'],
        calles: [CalleZona(nombre: 'Carlos Valdovinos', referencia: 'Límite sur')],
        poligonos: [
          [
            LatLng(-33.51, -70.64),
            LatLng(-33.51, -70.62),
            LatLng(-33.52, -70.62),
            LatLng(-33.52, -70.64),
          ],
        ],
      ),
    ],
  );
}

/// Anillo cerrado: repite el primer punto al final.
List<LatLng> _cerrado(List<LatLng> anillo) => [...anillo, anillo.first];

/// Largo de una linea en grados lat/lng, como lo mide el mapa.
double _largo(List<LatLng> puntos) {
  var total = 0.0;
  for (var i = 1; i < puntos.length; i++) {
    final dLat = puntos[i].latitude - puntos[i - 1].latitude;
    final dLng = puntos[i].longitude - puntos[i - 1].longitude;
    total += math.sqrt(dLat * dLat + dLng * dLng);
  }
  return total;
}

Finder _finderDeMarcador() => find.image(const AssetImage('assets/branding/icono_marcador.png'));

Future<void> _elegirComunaEnElSelector(WidgetTester tester, String nombreComuna) async {
  await tester.tap(find.byType(ComunaSelector));
  await tester.pumpAndSettle();
  await tester.tap(find.text(nombreComuna).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('el mapa tiene limites de zoom para no colapsar alejando hasta el mundo', (
    tester,
  ) async {
    // Sin minZoom, alejar el zoom hasta ver el continente/mundo hace colapsar
    // la app (reportado en produccion) -- probablemente el renderizador de
    // tiles vectoriales no da abasto a esa escala. minZoom mantiene la vista
    // dentro de Chile y alrededores como maximo alejamiento; maxZoom evita
    // acercar mas alla del detalle util de calles de este estilo de mapa.
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(resultadoCercanos: Covered([])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    final mapa = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(mapa.options.minZoom, 4.0);
    expect(mapa.options.maxZoom, 18.0);
  });

  testWidgets('el logo del AppBar queda centrado en todas las plataformas', (tester) async {
    // AppBar.centerTitle, sin fijarlo, depende de la plataforma: Flutter lo
    // centra por defecto en iOS/macOS pero lo deja a la izquierda en Android.
    // Probado en macOS toda la sesion se veia bien por esa razon -- recien se
    // detecto el problema real probando en un Android de verdad.
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(),
      locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pump();

    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    expect(appBar.centerTitle, isTrue);
  });

  testWidgets('permiso concedido y comuna cubierta muestra el mapa con un marcador', (
    tester,
  ) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    expect(_finderDeMarcador(), findsOneWidget);
  });

  testWidgets(
    'cada Marker tiene su propia key (no anidada en el child) para que MarkerLayer '
    'preserve su identidad entre repintados de camara y no parpadee al mover/zoomear',
    (tester) async {
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
        locationService: LocationServiceFalsa(
          permiso: LocationPermissionStatus.concedido,
          posicion: posicionDePrueba(),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();

      final capas = tester.widgetList<MarkerLayer>(find.byType(MarkerLayer)).toList();
      final capa = capas.firstWhere((c) => c.markers.isNotEmpty);
      expect(capa.markers, hasLength(1));
      expect(capa.markers.single.key, const ValueKey('1'));
    },
  );

  testWidgets('con iniciarAlMontar en false no arranca la carga por su cuenta', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: TickerMode(
          enabled: false,
          child: MapView(viewModel: viewModel, iniciarAlMontar: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(_finderDeMarcador(), findsNothing);
  });

  testWidgets(
    'con geolocalizacion y puntos cercanos, el mapa centra en mi ubicacion, no en el promedio de los puntos',
    (tester) async {
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
        locationService: LocationServiceFalsa(
          permiso: LocationPermissionStatus.concedido,
          posicion: posicionDePrueba(latitude: -33.55, longitude: -70.65),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();

      final mapa = tester.widget<FlutterMap>(find.byType(FlutterMap));
      expect(mapa.options.initialCenter, const LatLng(-33.55, -70.65));
    },
  );

  testWidgets('sin permiso de ubicacion no aparece el boton para centrar en mi ubicacion', (
    tester,
  ) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(comunas: [_laFlorida], resultadoCercanos: Covered([_punto()])),
      locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();
    await _elegirComunaEnElSelector(tester, 'La Florida');

    expect(find.byKey(const Key('boton-mi-ubicacion')), findsNothing);
  });

  testWidgets(
    'con permiso pero sin ninguna posicion en vivo todavia no aparece el boton',
    (tester) async {
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
        locationService: LocationServiceFalsa(
          permiso: LocationPermissionStatus.concedido,
          posicion: posicionDePrueba(),
          streamDePosicion: const Stream.empty(),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('boton-mi-ubicacion')), findsNothing);
    },
  );

  testWidgets(
    'geolocalizacion fuera de Chile: muestra el mapa centrado ahi, sin marcadores ni buscador',
    (tester) async {
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
        locationService: LocationServiceFalsa(
          permiso: LocationPermissionStatus.concedido,
          posicion: posicionDePrueba(latitude: -34.60, longitude: -58.38), // Buenos Aires
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();

      final mapa = tester.widget<FlutterMap>(find.byType(FlutterMap));
      expect(mapa.options.initialCenter, const LatLng(-34.60, -58.38));
      expect(_finderDeMarcador(), findsNothing);
      expect(find.byType(ComunaSelector), findsNothing);
      expect(find.textContaining('Fuera de rango'), findsOneWidget);
    },
  );

  testWidgets(
    'si el viewModel ya recibio una posicion en vivo antes de que la vista exista '
    '(la vista llega "tarde" al stream), el boton aparece de igual sin esperar un evento '
    'nuevo', (tester) async {
      final controlador = StreamController<Position>.broadcast();
      addTearDown(controlador.close);
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
        locationService: LocationServiceFalsa(
          permiso: LocationPermissionStatus.concedido,
          posicion: posicionDePrueba(),
          streamDePosicion: controlador.stream,
        ),
      );

      // Simula el orden real en el dispositivo: `iniciar()` (y su suscripcion
      // interna al stream) corre antes de que la pantalla del mapa exista.
      await viewModel.iniciar();
      controlador.add(posicionDePrueba(latitude: -33.60, longitude: -70.70));

      await tester.pumpWidget(
        MaterialApp(
          home: TickerMode(
            enabled: false,
            child: MapView(viewModel: viewModel, iniciarAlMontar: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('boton-mi-ubicacion')), findsOneWidget);
    },
  );

  testWidgets('tocar el boton centra el mapa en la ultima posicion en vivo conocida', (
    tester,
  ) async {
    final controlador = StreamController<Position>.broadcast();
    addTearDown(controlador.close);
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
        streamDePosicion: controlador.stream,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    controlador.add(posicionDePrueba(latitude: -33.60, longitude: -70.70));
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const Key('boton-mi-ubicacion')), findsOneWidget);
    await tester.tap(find.byKey(const Key('boton-mi-ubicacion')));
    await tester.pump();

    final mapa = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(mapa.mapController!.camera.center, const LatLng(-33.60, -70.70));
  });

  testWidgets(
    'tocar mi ubicacion con una comuna elegida limpia la comuna y recarga por geolocalizacion',
    (tester) async {
      final controlador = StreamController<Position>.broadcast();
      addTearDown(controlador.close);
      final apiClient = ApiClientFalso(
        comunas: [_laFlorida],
        puntosPorComuna: [_punto()],
        resultadoCercanos: Covered([_punto()]),
      );
      final viewModel = MapViewModel(
        apiClient: apiClient,
        locationService: LocationServiceFalsa(
          permiso: LocationPermissionStatus.concedido,
          posicion: posicionDePrueba(),
          streamDePosicion: controlador.stream,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();
      controlador.add(posicionDePrueba());
      await tester.pump();
      await tester.pump();

      await _elegirComunaEnElSelector(tester, 'La Florida');
      expect(viewModel.comunaSeleccionadaId, 'la-florida');

      await tester.tap(find.byKey(const Key('boton-mi-ubicacion')));
      await tester.pumpAndSettle();

      expect(viewModel.comunaSeleccionadaId, isNull);
      expect(viewModel.cuerpo, isA<ConDatos>());
      // 2: una vez al abrir (iniciar()), y otra vez al tocar "mi ubicacion" tras
      // elegir la comuna -- si el toque no disparara la recarga, se quedaria en 1.
      expect(apiClient.vecesLlamadoObtenerPuntosCercanos, 2);
    },
  );

  testWidgets('el selector de comuna esta siempre visible, incluso con puntos cargados', (
    tester,
  ) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ComunaSelector), findsOneWidget);
  });

  testWidgets('sin cobertura muestra el mensaje y el selector con la comuna disponible', (
    tester,
  ) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(comunas: [_laFlorida], resultadoCercanos: const NotCovered([])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('no está cubierta'), findsOneWidget);

    await tester.tap(find.byType(ComunaSelector));
    await tester.pumpAndSettle();

    expect(find.text('La Florida'), findsOneWidget);
  });

  testWidgets(
    'error de red muestra el mapa (sin puntos) con el boton reintentar encima, en vez de una pantalla de error',
    (tester) async {
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(excepcion: const ReciclaiApiException('fallo simulado')),
        locationService: LocationServiceFalsa(
          permiso: LocationPermissionStatus.concedido,
          posicion: posicionDePrueba(),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();

      // El mapa esta visible y usable, no una pantalla de error que lo tapa.
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
    },
  );

  testWidgets(
    'el boton reintentar sigue visible hasta que el usuario lo presiona, incluso si falla otra vez',
    (tester) async {
      final apiClient = ApiClientFalso(
        excepcion: const ReciclaiApiException('fallo simulado'),
      );
      final viewModel = MapViewModel(
        apiClient: apiClient,
        locationService: LocationServiceFalsa(
          permiso: LocationPermissionStatus.concedido,
          posicion: posicionDePrueba(),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();
      expect(find.text('Reintentar'), findsOneWidget);

      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();

      // Sigue fallando -> el boton no desaparece solo, el usuario puede
      // volver a tocarlo.
      expect(find.text('Reintentar'), findsOneWidget);
    },
  );

  testWidgets('tocar un punto abre su detalle', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    await tester.tap(_finderDeMarcador());
    await tester.pumpAndSettle();

    expect(find.text('Punto Limpio'), findsOneWidget);
    expect(find.text('Av. Siempre Viva 123'), findsOneWidget);
  });

  testWidgets('tocar un punto con posicion en vivo conocida muestra la distancia', (tester) async {
    final controlador = StreamController<Position>.broadcast();
    addTearDown(controlador.close);
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
        streamDePosicion: controlador.stream,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    controlador.add(posicionDePrueba(latitude: -33.60, longitude: -70.70));
    await tester.pump();
    await tester.pump();

    await tester.tap(_finderDeMarcador());
    await tester.pumpAndSettle();

    expect(find.textContaining(' km'), findsOneWidget);
  });

  testWidgets('elegir una comuna del selector la pide y muestra sus puntos', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(
        comunas: [_laFlorida],
        resultadoCercanos: const NotCovered([]),
        puntosPorComuna: [_punto()],
      ),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    await _elegirComunaEnElSelector(tester, 'La Florida');

    expect(_finderDeMarcador(), findsOneWidget);
  });

  testWidgets(
    'al recargar (por ejemplo al elegir otra comuna) el mapa anterior sigue visible con un '
    'spinner encima, en vez de reemplazarse por una pantalla en blanco', (tester) async {
      final completer = Completer<List<RecyclingPoint>>();
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(
          comunas: [_laFlorida],
          resultadoCercanos: Covered([_punto()]),
          completerPuntosPorComuna: completer,
        ),
        locationService: LocationServiceFalsa(
          permiso: LocationPermissionStatus.concedido,
          posicion: posicionDePrueba(),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();
      expect(_finderDeMarcador(), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      // Queda pendiente en el completer -- `cuerpo` pasa a `Cargando()` pero la
      // recarga todavia no termino, asi que el frame intermedio es estable y se
      // puede inspeccionar en vez de tener que adivinar si el pump lo alcanza.
      unawaited(viewModel.seleccionarComuna('la-florida'));
      await tester.pump();

      expect(
        _finderDeMarcador(),
        findsOneWidget,
        reason: 'el mapa/marcador anterior debe seguir visible mientras recarga',
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completer.complete([_punto()]);
      await tester.pumpAndSettle();
    },
  );

  testWidgets('el selector sigue visible despues de elegir una comuna (no desaparece)', (
    tester,
  ) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(
        comunas: [_laFlorida],
        resultadoCercanos: const NotCovered([]),
        puntosPorComuna: [_punto()],
      ),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    await _elegirComunaEnElSelector(tester, 'La Florida');

    expect(find.byType(ComunaSelector), findsOneWidget);
    expect(_finderDeMarcador(), findsOneWidget);
  });

  testWidgets(
      'elegir una comuna sin puntos centra el mapa en el centro de la comuna, no en Santiago', (
    tester,
  ) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(comunas: [_laFlorida], resultadoCercanos: const NotCovered([])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    await _elegirComunaEnElSelector(tester, 'La Florida');

    final mapa = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(mapa.options.initialCenter, _laFlorida.centro);
  });

  testWidgets('el detalle de un punto muestra el nombre legible del material, no el codigo', (
    tester,
  ) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(
        resultadoCercanos: Covered([_punto()]),
        materiales: [const modelo_material.Material(codigo: 'plastico', nombre: 'Plástico')],
      ),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    await tester.tap(_finderDeMarcador());
    await tester.pumpAndSettle();

    expect(find.text('Plástico'), findsOneWidget);
    expect(find.text('plastico'), findsNothing);
  });

  testWidgets(
    'el filtro de materiales activo no muestra chips sobre la barra del mapa '
    '(solo viven dentro de la hoja de seleccion)',
    (tester) async {
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(
          resultadoCercanos: Covered([_punto()]),
          materiales: const [
            modelo_material.Material(codigo: 'plastico', nombre: 'Plástico'),
            modelo_material.Material(codigo: 'vidrio', nombre: 'Vidrio'),
          ],
        ),
        locationService: LocationServiceFalsa(
          permiso: LocationPermissionStatus.concedido,
          posicion: posicionDePrueba(),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();
      viewModel.aplicarFiltroMateriales({'plastico', 'vidrio'});
      await tester.pump();

      expect(find.byType(InputChip), findsNothing);
      // El icono del filtro sigue siendo el unico indicio sobre el mapa.
      expect(find.byIcon(Icons.filter_alt), findsOneWidget);
    },
  );

  testWidgets('el boton del tour aparece en la AppBar', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(),
      locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
    );

    await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('tour-trigger-button')), findsOneWidget);
  });

  testWidgets('tocar el boton del tour abre el primer paso', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(),
      locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
    );

    await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('tour-trigger-button')));
    await tester.pump();

    expect(find.text('El mapa'), findsOneWidget);
  });

  testWidgets('el tour explica el selector de radio de 3/5/7 km', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
      locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();
    await _elegirComunaEnElSelector(tester, 'La Florida');

    await tester.tap(find.byKey(const Key('tour-trigger-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('tour-siguiente')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('tour-siguiente')));
    await tester.pump();

    expect(find.text('Busca por cercanía'), findsOneWidget);
    expect(
      find.text(
        'Elige 3, 5 o 7 km a la redonda tuyo, sin importar la comuna — útil si vives '
        'cerca del límite entre dos comunas. Toca "Off" para volver a la búsqueda normal.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('sin camionReciclajeViewModel el tour no tiene el paso del camion', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
      locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();
    await _elegirComunaEnElSelector(tester, 'La Florida');

    await tester.tap(find.byKey(const Key('tour-trigger-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('tour-siguiente')));
    await tester.pump();

    expect(find.text('Camión de reciclaje'), findsNothing);
    expect(find.text('Elige tu comuna'), findsOneWidget);
  });

  testWidgets(
    'sin permiso de ubicacion, Siguiente salta el paso del boton de ubicacion',
    (tester) async {
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
        locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
      );

      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();
      await _elegirComunaEnElSelector(tester, 'La Florida');

      await tester.tap(find.byKey(const Key('tour-trigger-button')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('tour-siguiente')));
      await tester.pump();

      expect(find.text('Elige tu comuna'), findsOneWidget);
    },
  );

  testWidgets('Saltar cierra el tour y el boton se puede volver a tocar despues', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(),
      locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
    );

    await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('tour-trigger-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('tour-saltar')));
    await tester.pump();

    expect(find.text('El mapa'), findsNothing);

    await tester.tap(find.byKey(const Key('tour-trigger-button')));
    await tester.pump();

    expect(find.text('El mapa'), findsOneWidget);
  });

  testWidgets(
    'tocar el boton del tour dos veces seguidas no deja un segundo tour huerfano',
    (tester) async {
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(),
        locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
      );

      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('tour-trigger-button')));
      await tester.pump();
      // Invoca el callback directo (no un tap por coordenadas, que ya quedaria
      // bloqueado por el overlay) para simular lo que puede pasar via
      // TalkBack/semantics, que no pasa por hit-testing normal: si el tour ya
      // esta abierto, activar el boton de nuevo NO debe crear una segunda
      // instancia — de lo contrario, cerrar una con "Saltar" deja la otra en
      // pantalla sin ninguna forma de cerrarla.
      tester.widget<TourTriggerButton>(find.byType(TourTriggerButton)).onTap();
      await tester.pump();

      expect(find.byType(TourOverlay), findsOneWidget);

      await tester.tap(find.byKey(const Key('tour-saltar')));
      await tester.pump();

      expect(find.byType(TourOverlay), findsNothing);
    },
  );

  testWidgets(
    'el boton atras del sistema cierra el tour en vez de salir de la pantalla',
    (tester) async {
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(),
        locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
      );
      final navigatorKey = GlobalKey<NavigatorState>();

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: TickerMode(enabled: false, child: MapView(viewModel: viewModel)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('tour-trigger-button')));
      await tester.pump();
      expect(find.text('El mapa'), findsOneWidget);

      // maybePop() en si mismo no confirma si la ruta cambio o no (delega la
      // decision al PopScope y su valor de retorno no distingue eso) — lo que
      // importa observar es el efecto real: el tour se cierra y seguimos en
      // MapView, no en otra pantalla.
      await navigatorKey.currentState!.maybePop();
      await tester.pump();

      expect(find.text('El mapa'), findsNothing);
      expect(find.byType(MapView), findsOneWidget);
    },
  );

  testWidgets('el primer paso del tour muestra el icono real de un pin', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(),
      locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('tour-trigger-button')));
    await tester.pump();

    expect(_finderDeMarcador(), findsOneWidget);
  });

  testWidgets('con filtro de materiales sin resultados, aparece el boton de busqueda ampliada',
      (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    viewModel.aplicarFiltroMateriales({'material-sin-puntos'});
    await tester.pump();

    expect(find.text('Buscar en 15 km'), findsOneWidget);
    // El filtro sin resultados deja pendiente el temporizador del aviso (3s) --
    // sin descartarlo, el binding de test se queja de un Timer pendiente al
    // terminar.
    viewModel.dispose();
  });

  testWidgets('sin filtro de materiales, no aparece el boton de busqueda ampliada', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    expect(find.text('Buscar en 15 km'), findsNothing);
  });

  testWidgets('tocar el boton de busqueda ampliada pide el radio de 15km y lo hace desaparecer',
      (tester) async {
    // El resultado del radio amplio debe traer el material filtrado -- si no,
    // el filtro seguiria sin encontrar nada despues de buscar y el boton no
    // desapareceria, que es justo lo que este test quiere probar.
    final puntoConMaterialFiltrado = RecyclingPoint(
      id: '2',
      nombre: 'Punto Lejano',
      direccion: 'Otra direccion',
      ubicacion: const LatLng(-33.60, -70.70),
      tipo: 'punto_limpio',
      materiales: const ['material-sin-puntos'],
      horario: null,
      esEmpresa: false,
      sitioWeb: null,
      confianza: 'media',
    );
    final apiClient = ApiClientFalso(
      resultadoCercanos: Covered([_punto()]),
      resultadoEnRadio: [puntoConMaterialFiltrado],
    );
    final viewModel = MapViewModel(
      apiClient: apiClient,
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();
    viewModel.aplicarFiltroMateriales({'material-sin-puntos'});
    await tester.pump();
    expect(find.text('Buscar en 15 km'), findsOneWidget);

    await tester.tap(find.text('Buscar en 15 km'));
    await tester.pumpAndSettle();

    expect(apiClient.ultimoRadioMetrosPedido, 15000.0);
    expect(find.text('Buscar en 15 km'), findsNothing);
  });

  testWidgets(
      'apenas se toca "Buscar en 15 km", el boton y su X desaparecen de inmediato, '
      'sin esperar a que la busqueda termine', (tester) async {
    final completer = Completer<List<RecyclingPoint>>();
    final apiClient = ApiClientFalso(
      resultadoCercanos: Covered([_punto()]),
      completerPuntosEnRadio: completer,
    );
    final viewModel = MapViewModel(
      apiClient: apiClient,
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();
    viewModel.aplicarFiltroMateriales({'material-sin-puntos'});
    await tester.pump();
    expect(find.text('Buscar en 15 km'), findsOneWidget);
    expect(find.byKey(const Key('cerrar-busqueda-ampliada')), findsOneWidget);

    await tester.tap(find.text('Buscar en 15 km'));
    await tester.pump();

    expect(find.text('Buscar en 15 km'), findsNothing);
    expect(find.byKey(const Key('cerrar-busqueda-ampliada')), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    completer.complete([_punto()]);
    await tester.pumpAndSettle();
    viewModel.dispose();
  });

  testWidgets(
      'el boton de busqueda ampliada se ve como un boton (no como texto plano)',
      (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();
    viewModel.aplicarFiltroMateriales({'material-sin-puntos'});
    await tester.pump();

    expect(find.widgetWithText(FilledButton, 'Buscar en 15 km'), findsOneWidget);
    // El filtro sin resultados tambien deja pendiente el temporizador del
    // aviso de 3s (toast) -- ver nota en los tests de ese grupo.
    viewModel.dispose();
  });

  testWidgets(
      'el aviso de busqueda ampliada tiene una X para cerrarlo sin tener que buscar',
      (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();
    viewModel.aplicarFiltroMateriales({'material-sin-puntos'});
    await tester.pump();
    expect(find.text('Buscar en 15 km'), findsOneWidget);

    expect(find.byKey(const Key('cerrar-busqueda-ampliada')), findsOneWidget);
    viewModel.dispose();
  });

  testWidgets(
      'tocar la X del aviso de busqueda ampliada lo cierra sin pedir el radio de 15km',
      (tester) async {
    final apiClient = ApiClientFalso(resultadoCercanos: Covered([_punto()]));
    final viewModel = MapViewModel(
      apiClient: apiClient,
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();
    viewModel.aplicarFiltroMateriales({'material-sin-puntos'});
    await tester.pump();
    expect(find.text('Buscar en 15 km'), findsOneWidget);

    await tester.tap(find.byKey(const Key('cerrar-busqueda-ampliada')));
    await tester.pump();

    expect(find.text('Buscar en 15 km'), findsNothing);
    expect(apiClient.vecesLlamadoObtenerPuntosEnRadio, 0);
    viewModel.dispose();
  });

  group('geometria del aviso de 3 segundos junto al de busqueda ampliada', () {
    // En modo geolocalizacion, un filtro sin resultados dispara ambos a la
    // vez (el toast de 3s y el aviso con el boton de 15km) -- un tester pidio
    // que se vean como un solo bloque: el toast justo arriba del aviso con
    // el boton (separados ~2px) y ambos centrados.
    Future<MapViewModel> montarConAmbosAvisos(WidgetTester tester) async {
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
        locationService: LocationServiceFalsa(
          permiso: LocationPermissionStatus.concedido,
          posicion: posicionDePrueba(),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();
      viewModel.aplicarFiltroMateriales({'material-sin-puntos'});
      await tester.pump();
      return viewModel;
    }

    testWidgets('el toast de 3s queda justo arriba del aviso con el boton, separados ~2px',
        (tester) async {
      final viewModel = await montarConAmbosAvisos(tester);

      final abajoToast = tester.getBottomLeft(find.byKey(const Key('caja-aviso-sin-resultados'))).dy;
      final arribaBanner = tester.getTopLeft(find.byKey(const Key('caja-busqueda-ampliada'))).dy;

      expect(arribaBanner - abajoToast, 2);
      viewModel.dispose();
    });

    testWidgets('ambos quedan centrados horizontalmente, igual que entre si',
        (tester) async {
      final viewModel = await montarConAmbosAvisos(tester);

      final centroToast = tester.getCenter(find.byKey(const Key('caja-aviso-sin-resultados'))).dx;
      final centroBanner = tester.getCenter(find.byKey(const Key('caja-busqueda-ampliada'))).dx;
      final centroPantalla = tester.getSize(find.byType(MaterialApp)).width / 2;

      expect(centroToast, centroBanner);
      expect(centroToast, closeTo(centroPantalla, 1));
      viewModel.dispose();
    });

    testWidgets('el boton "Buscar en 15 km" aparece centrado, no pegado a un costado',
        (tester) async {
      final viewModel = await montarConAmbosAvisos(tester);

      final centroBoton = tester.getCenter(find.widgetWithText(FilledButton, 'Buscar en 15 km')).dx;
      final centroBanner = tester.getCenter(find.byKey(const Key('caja-busqueda-ampliada'))).dx;

      expect(centroBoton, closeTo(centroBanner, 1));
      viewModel.dispose();
    });

    testWidgets('el aviso de busqueda ampliada ya no muestra el mensaje de texto', (tester) async {
      final viewModel = await montarConAmbosAvisos(tester);

      expect(find.text('Sin puntos con este filtro cerca de ti.'), findsNothing);
      viewModel.dispose();
    });

    testWidgets('la X del aviso de busqueda ampliada esta dentro de un circulo', (tester) async {
      final viewModel = await montarConAmbosAvisos(tester);

      final material = tester.widget<Material>(
        find.descendant(
          of: find.byKey(const Key('cerrar-busqueda-ampliada')),
          matching: find.byType(Material),
        ).first,
      );
      expect(material.shape, isA<CircleBorder>());
      viewModel.dispose();
    });

    testWidgets(
        'la X queda pegada a la esquina superior derecha del boton, no lejos de el',
        (tester) async {
      // Un tester vio la X muy separada del boton -- antes quedaba alineada
      // al borde derecho de todo el bloque (mismo ancho que el toast de
      // arriba), mientras el boton quedaba centrado mas angosto, lejos de
      // ella. La distancia entre la X y la esquina del boton debe ser chica
      // para que se asuma que le pertenece.
      final viewModel = await montarConAmbosAvisos(tester);

      final centroX = tester.getCenter(find.byKey(const Key('cerrar-busqueda-ampliada')));
      final esquinaBoton = tester.getTopRight(find.widgetWithText(FilledButton, 'Buscar en 15 km'));

      expect((centroX - esquinaBoton).distance, lessThan(20));
      viewModel.dispose();
    });

    testWidgets('el boton "Buscar en 15 km" usa el verde claro de la app (primaryContainer)',
        (tester) async {
      final viewModel = await montarConAmbosAvisos(tester);

      final finder = find.widgetWithText(FilledButton, 'Buscar en 15 km');
      final boton = tester.widget<FilledButton>(finder);
      final colores = Theme.of(tester.element(finder)).colorScheme;

      expect(boton.style?.backgroundColor?.resolve({}), colores.primaryContainer);
      viewModel.dispose();
    });

    testWidgets(
        'con el selector de radio abierto, el bloque de avisos se oculta para no '
        'superponerse con el panel',
        (tester) async {
      final viewModel = await montarConAmbosAvisos(tester);
      await tester.tap(find.byIcon(Icons.wifi_tethering_outlined));
      await tester.pump();

      expect(find.byKey(const Key('caja-aviso-sin-resultados')), findsNothing);
      expect(find.byKey(const Key('caja-busqueda-ampliada')), findsNothing);
      expect(find.text('Off'), findsOneWidget);
      viewModel.dispose();
    });
  });

  testWidgets('el tour explica el boton de busqueda ampliada cuando esta visible', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();
    viewModel.aplicarFiltroMateriales({'material-sin-puntos'});
    await tester.pump();

    await tester.tap(find.byKey(const Key('tour-trigger-button')));
    await tester.pump();
    // "Siguiente" salta directo al proximo paso montado en un solo toque --
    // el paso "Tu ubicacion" no se monta en este test (no hay ningun evento
    // de posicion en vivo, solo la posicion inicial de iniciar()), asi que
    // la secuencia real de pasos montados es: El mapa, Elige tu comuna,
    // Busca por cercania, Filtra por material, Busca mas lejos -- 4 toques
    // desde el primer paso.
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byKey(const Key('tour-siguiente')));
      await tester.pump();
    }

    expect(find.text('Busca más lejos'), findsOneWidget);
    // El filtro sin resultados deja pendiente el temporizador del aviso (3s).
    viewModel.dispose();
  });

  testWidgets('el tour explica el aviso temporal de "sin resultados"', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
      locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();
    await _elegirComunaEnElSelector(tester, _laFlorida.nombre);

    await tester.tap(find.byKey(const Key('tour-trigger-button')));
    await tester.pump();
    // Sin geolocalizacion (comuna elegida a mano, sin permiso), los pasos
    // "Tu ubicacion" y "Busca mas lejos" no se montan -- la secuencia real es:
    // El mapa, Elige tu comuna, Busca por cercania, Filtra por material,
    // Avisos temporales -- 4 toques desde el primer paso. Este paso no tiene
    // anchorKey (como "Detalle de un punto"), asi que siempre se monta.
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byKey(const Key('tour-siguiente')));
      await tester.pump();
    }

    expect(find.text('Avisos temporales'), findsOneWidget);
  });

  testWidgets(
      'el tour se salta el paso de busqueda ampliada cuando no esta visible (caso normal)',
      (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('tour-trigger-button')));
    await tester.pump();

    expect(find.text('Busca más lejos'), findsNothing);
  });

  testWidgets(
      'despues de una busqueda ampliada exitosa, la camara encuadra el punto encontrado',
      (tester) async {
    // Lejos de la ubicacion del usuario -- a zoom 15 centrado en el usuario
    // (comportamiento normal para geolocalizacion) quedaria fuera de vista.
    const posicionUsuario = LatLng(-33.50, -70.60);
    const puntoLejano = LatLng(-33.65, -70.75);
    final apiClient = ApiClientFalso(
      resultadoCercanos: Covered([_punto()]),
      resultadoEnRadio: [
        RecyclingPoint(
          id: '2',
          nombre: 'Punto Lejano',
          direccion: 'Otra direccion',
          ubicacion: puntoLejano,
          tipo: 'punto_limpio',
          materiales: const ['material-sin-puntos'],
          horario: null,
          esEmpresa: false,
          sitioWeb: null,
          confianza: 'media',
        ),
      ],
    );
    final viewModel = MapViewModel(
      apiClient: apiClient,
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(
          latitude: posicionUsuario.latitude,
          longitude: posicionUsuario.longitude,
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();
    viewModel.aplicarFiltroMateriales({'material-sin-puntos'});
    await tester.pump();

    await tester.tap(find.text('Buscar en 15 km'));
    await tester.pumpAndSettle();

    final mapa = tester.widget<FlutterMap>(find.byType(FlutterMap));
    final bounds = mapa.mapController!.camera.visibleBounds;
    expect(bounds.contains(posicionUsuario), isTrue);
    expect(bounds.contains(puntoLejano), isTrue);
  });

  group('aviso temporal de "sin resultados" para el filtro de materiales', () {
    testWidgets(
        'un filtro de materiales sin resultados muestra el aviso con una X para cerrarlo',
        (tester) async {
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(
          comunas: [_laFlorida],
          puntosPorComuna: [_punto()],
        ),
        locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
      );
      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();
      await _elegirComunaEnElSelector(tester, _laFlorida.nombre);

      viewModel.aplicarFiltroMateriales({'material-sin-puntos'});
      await tester.pump();

      expect(find.text('No hay puntos cercanos para el filtro indicado'), findsOneWidget);
      expect(find.byIcon(Icons.close), findsOneWidget);
      viewModel.dispose();
    });

    testWidgets('tocar la X del aviso lo cierra antes de que pasen los 3 segundos', (tester) async {
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(
          comunas: [_laFlorida],
          puntosPorComuna: [_punto()],
        ),
        locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
      );
      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();
      await _elegirComunaEnElSelector(tester, _laFlorida.nombre);
      viewModel.aplicarFiltroMateriales({'material-sin-puntos'});
      await tester.pump();
      expect(find.text('No hay puntos cercanos para el filtro indicado'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();

      expect(find.text('No hay puntos cercanos para el filtro indicado'), findsNothing);
    });

    testWidgets('el aviso se cierra solo despues de 3 segundos', (tester) async {
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(
          comunas: [_laFlorida],
          puntosPorComuna: [_punto()],
        ),
        locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
      );
      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();
      await _elegirComunaEnElSelector(tester, _laFlorida.nombre);
      viewModel.aplicarFiltroMateriales({'material-sin-puntos'});
      await tester.pump();
      expect(find.text('No hay puntos cercanos para el filtro indicado'), findsOneWidget);

      await tester.pump(const Duration(seconds: 3));

      expect(find.text('No hay puntos cercanos para el filtro indicado'), findsNothing);
    });

    testWidgets(
        'si buscarEnRadioAmplio sigue sin encontrar nada con el filtro, tambien muestra el aviso',
        (tester) async {
      final apiClient = ApiClientFalso(
        resultadoCercanos: Covered([_punto()]),
        resultadoEnRadio: [_punto()],
      );
      final viewModel = MapViewModel(
        apiClient: apiClient,
        locationService: LocationServiceFalsa(
          permiso: LocationPermissionStatus.concedido,
          posicion: posicionDePrueba(),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();
      viewModel.aplicarFiltroMateriales({'material-sin-puntos'});
      await tester.pump();

      await tester.tap(find.text('Buscar en 15 km'));
      await tester.pumpAndSettle();

      // Mensaje mas largo que el de un filtro normal -- ya no se ofrece el
      // boton de 15km de nuevo (mostrarBusquedaAmpliada pasa a false), asi
      // que el aviso sugiere una salida en vez de repetir lo mismo.
      expect(
        find.text(
          'No hay puntos cercanos para el filtro indicado. Prueba otros materiales o '
          'borra el filtro.',
        ),
        findsOneWidget,
      );
      expect(find.text('Buscar en 15 km'), findsNothing);
      viewModel.dispose();
    });
  });

  testWidgets('el panel de radio no se ve hasta tocar el disparador', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    expect(find.text('Off'), findsNothing);
  });

  testWidgets('tocar el disparador abre el panel con las 4 opciones', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.wifi_tethering_outlined));
    await tester.pump();

    expect(find.text('Off'), findsOneWidget);
    expect(find.text('3 km'), findsOneWidget);
    expect(find.text('5 km'), findsOneWidget);
    expect(find.text('7 km'), findsOneWidget);
  });

  testWidgets('elegir una distancia cierra el panel', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(resultadoEnRadio: []),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.wifi_tethering_outlined));
    await tester.pump();

    await tester.tap(find.text('3 km'));
    await tester.pumpAndSettle();

    expect(find.text('Off'), findsNothing);
    expect(viewModel.radioMetrosSeleccionado, 3000);
  });

  testWidgets('tocar afuera del panel lo cierra sin cambiar el radio', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.wifi_tethering_outlined));
    await tester.pump();

    // Un punto dentro del body (debajo del AppBar, que mide 64 de alto) pero
    // lejos de la barra y del panel.
    await tester.tapAt(const Offset(20, 150));
    await tester.pump();

    expect(find.text('Off'), findsNothing);
    expect(viewModel.radioMetrosSeleccionado, isNull);
  });

  testWidgets('la X del panel lo cierra sin cambiar el radio', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.wifi_tethering_outlined));
    await tester.pump();

    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();

    expect(find.text('Off'), findsNothing);
    expect(viewModel.radioMetrosSeleccionado, isNull);
  });

  testWidgets('con un NotificacionesViewModel, muestra la campana; sin uno, no', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(),
      locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    expect(find.byIcon(Icons.notifications_outlined), findsNothing);

    SharedPreferences.setMockInitialValues({});
    final notificacionesViewModel = NotificacionesViewModel(apiClient: ApiClientFalso());
    await tester.pumpWidget(
      MaterialApp(
        home: TickerMode(
          enabled: false,
          child: MapView(viewModel: viewModel, notificacionesViewModel: notificacionesViewModel),
        ),
      ),
    );

    expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);
  });

  testWidgets('el tour explica la campana de notificaciones', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
      locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
    );
    SharedPreferences.setMockInitialValues({});
    final notificacionesViewModel = NotificacionesViewModel(apiClient: ApiClientFalso());

    await tester.pumpWidget(
      MaterialApp(
        home: TickerMode(
          enabled: false,
          child: MapView(viewModel: viewModel, notificacionesViewModel: notificacionesViewModel),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _elegirComunaEnElSelector(tester, _laFlorida.nombre);

    await tester.tap(find.byKey(const Key('tour-trigger-button')));
    await tester.pump();
    // Sin geolocalizacion (comuna elegida a mano, sin permiso) y sin filtro
    // de materiales aplicado, la secuencia real es: El mapa, Elige tu
    // comuna, Busca por cercania, Filtra por material, Avisos temporales,
    // Detalle de un punto, Notificaciones (nuevo, al final) -- 6 toques
    // desde el primer paso. La campana esta siempre montada (no depende del
    // estado de busqueda, a diferencia de "Busca mas lejos"), asi que este
    // paso nunca se salta mientras haya un NotificacionesViewModel.
    for (var i = 0; i < 6; i++) {
      await tester.tap(find.byKey(const Key('tour-siguiente')));
      await tester.pump();
    }

    expect(find.text('Notificaciones'), findsOneWidget);
    expect(
      find.text('Toca la campana para ver avisos y novedades de la app.'),
      findsOneWidget,
    );
  });

  testWidgets('el tour explica el menu de hamburguesa, sin fijarse a las opciones actuales', (
    tester,
  ) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
      locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
    );
    SharedPreferences.setMockInitialValues({});
    final notificacionesViewModel = NotificacionesViewModel(apiClient: ApiClientFalso());

    await tester.pumpWidget(
      MaterialApp(
        home: TickerMode(
          enabled: false,
          child: MapView(viewModel: viewModel, notificacionesViewModel: notificacionesViewModel),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _elegirComunaEnElSelector(tester, _laFlorida.nombre);

    await tester.tap(find.byKey(const Key('tour-trigger-button')));
    await tester.pump();
    // Mismo recorrido que el test de la campana, 1 paso mas despues de
    // Notificaciones (nuevo, al final) -- 7 toques desde el primer paso.
    for (var i = 0; i < 7; i++) {
      await tester.tap(find.byKey(const Key('tour-siguiente')));
      await tester.pump();
    }

    expect(find.text('Más opciones'), findsOneWidget);
    // El cuerpo habla de "más opciones" en general, no de "Como reciclar"
    // puntualmente -- el menu va a seguir creciendo, no se quiere tener que
    // actualizar el texto del tour cada vez que se agregue una opcion nueva.
    expect(
      find.text(
        'Toca el menú para ver más de lo que ReciclAI tiene para ti — esta sección '
        'sigue creciendo.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('el menu de hamburguesa abre el menu lateral con "Como reciclar"', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(),
      locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    expect(find.text('♻️ Cómo reciclar'), findsOneWidget);
  });

  testWidgets('el icono de hamburguesa tiene contorno negro para notarse mejor', (tester) async {
    final viewModel = MapViewModel(
      apiClient: ApiClientFalso(),
      locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
    );

    await tester.pumpWidget(
      MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
    );
    await tester.pumpAndSettle();

    final icono = tester.widget<Icon>(find.byIcon(Icons.menu));
    expect(icono.shadows, isNotNull);
    expect(icono.shadows, isNotEmpty);
    expect(icono.color, colorVerdeLogo);
  });

  group('boton del camion de reciclaje', () {
    const etiqueta = '¿Cuándo pasa el camión?';

    // Con los tickers prendidos el boton del tour late sin fin y
    // pumpAndSettle nunca termina: se avanza un tiempo fijo que alcanza para
    // el trazo completo (1800 ms) y la aparicion de los numeros.
    Future<void> asentar(WidgetTester tester, {bool animar = true}) async {
      if (!animar) {
        await tester.pumpAndSettle();
        return;
      }
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
    }

    Future<void> elegirComuna(WidgetTester tester, String nombreComuna) async {
      await tester.tap(find.byType(ComunaSelector));
      await asentar(tester);
      await tester.tap(find.text(nombreComuna).last);
      await asentar(tester);
    }

    Future<void> montarConCamion(
      WidgetTester tester,
      MapViewModel viewModel,
      ApiClientFalso apiClientCamion, {
      bool iniciarAlMontar = true,
      bool animar = false,
      bool sinAnimaciones = false,
      CamionReciclajeViewModel? camionViewModel,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: sinAnimaciones),
              child: TickerMode(
                // Apagado por defecto; las pruebas del trazo del contorno lo
                // prenden para que la animacion avance.
                enabled: animar,
                child: MapView(
                  viewModel: viewModel,
                  camionReciclajeViewModel:
                      camionViewModel ?? CamionReciclajeViewModel(apiClient: apiClientCamion),
                  iniciarAlMontar: iniciarAlMontar,
                ),
              ),
            ),
          ),
        ),
      );
      await asentar(tester, animar: animar);
    }

    MapViewModel conUbicacionEnVivo(
      StreamController<Position> controlador, {
      List<Comuna> comunas = const [],
    }) => MapViewModel(
      apiClient: ApiClientFalso(comunas: comunas, resultadoCercanos: Covered([_punto()])),
      locationService: LocationServiceFalsa(
        permiso: LocationPermissionStatus.concedido,
        posicion: posicionDePrueba(),
        streamDePosicion: controlador.stream,
      ),
    );

    MapViewModel sinPermiso(ApiClientFalso apiClient) => MapViewModel(
      apiClient: apiClient,
      locationService: LocationServiceFalsa(permiso: LocationPermissionStatus.denegado),
    );

    testWidgets('el boton del camion esta debajo del de ubicacion', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final controlador = StreamController<Position>.broadcast();
      addTearDown(controlador.close);
      final viewModel = conUbicacionEnVivo(controlador);
      await viewModel.iniciar();
      controlador.add(posicionDePrueba());

      await montarConCamion(tester, viewModel, ApiClientFalso(), iniciarAlMontar: false);

      expect(
        tester.getTopLeft(find.byKey(const Key('boton-camion'))).dy,
        greaterThan(tester.getBottomLeft(find.byKey(const Key('boton-mi-ubicacion'))).dy),
      );
    });

    testWidgets('sin boton de ubicacion el camion sube', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(tester, viewModel, ApiClientFalso());
      await _elegirComunaEnElSelector(tester, _laFlorida.nombre);

      expect(find.byKey(const Key('boton-mi-ubicacion')), findsNothing);
      expect(
        tester.getTopLeft(find.byKey(const Key('boton-camion'))).dy -
            tester.getTopLeft(find.byType(FlutterMap)).dy,
        espacioMd,
      );
    });

    testWidgets('primer uso muestra la etiqueta y al tocar se oculta para siempre', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_sanJoaquin], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(
        tester,
        viewModel,
        ApiClientFalso(servicioRetiro: _servicioSanJoaquin()),
      );
      await _elegirComunaEnElSelector(tester, _sanJoaquin.nombre);
      expect(find.text(etiqueta), findsOneWidget);

      await tester.tap(find.byKey(const Key('boton-camion')));
      await tester.pumpAndSettle();

      expect(find.text(etiqueta), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('camion_visto'), isTrue);
    });

    testWidgets('si ya se vio, no muestra la etiqueta', (tester) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(tester, viewModel, ApiClientFalso());
      await _elegirComunaEnElSelector(tester, _laFlorida.nombre);

      expect(find.byKey(const Key('boton-camion')), findsOneWidget);
      expect(find.text(etiqueta), findsNothing);
    });

    testWidgets('tocar abre la hoja con la comuna seleccionada', (tester) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_sanJoaquin], puntosPorComuna: [_punto()]),
      );
      final apiClientCamion = ApiClientFalso(servicioRetiro: _servicioSanJoaquin());

      await montarConCamion(tester, viewModel, apiClientCamion);
      await _elegirComunaEnElSelector(tester, _sanJoaquin.nombre);
      await tester.tap(find.byKey(const Key('boton-camion')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('hoja-camion')), findsOneWidget);
      expect(apiClientCamion.ultimaComunaIdServicioRetiro, '13129');
      expect(apiClientCamion.ultimaUbicacionServicioRetiro, isNull);
    });

    testWidgets('con comuna y ubicacion en vivo, consulta por comuna y abre con la ubicacion', (tester) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final controlador = StreamController<Position>.broadcast();
      addTearDown(controlador.close);
      final viewModel = conUbicacionEnVivo(controlador, comunas: [_sanJoaquin]);
      await viewModel.iniciar();
      controlador.add(posicionDePrueba(latitude: -33.49, longitude: -70.63));
      final apiClientCamion = ApiClientFalso(servicioRetiro: _servicioSanJoaquin());
      final camionViewModel = _CamionEspia(apiClientCamion);

      await montarConCamion(tester, viewModel, apiClientCamion, camionViewModel: camionViewModel);
      await _elegirComunaEnElSelector(tester, _sanJoaquin.nombre);
      await tester.tap(find.byKey(const Key('boton-camion')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('hoja-camion')), findsOneWidget);
      expect(apiClientCamion.ultimaComunaIdServicioRetiro, '13129');
      expect(camionViewModel.comunaIdAbierta, '13129');
      expect(camionViewModel.ubicacionAbierta, const LatLng(-33.49, -70.63));
    });

    testWidgets('sin comuna, tocar abre la hoja con la ubicacion en vivo', (tester) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final controlador = StreamController<Position>.broadcast();
      addTearDown(controlador.close);
      final viewModel = conUbicacionEnVivo(controlador);
      await viewModel.iniciar();
      controlador.add(posicionDePrueba(latitude: -33.49, longitude: -70.63));
      final apiClientCamion = ApiClientFalso(servicioRetiro: _servicioSanJoaquin());

      await montarConCamion(tester, viewModel, apiClientCamion, iniciarAlMontar: false);
      await tester.tap(find.byKey(const Key('boton-camion')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('hoja-camion')), findsOneWidget);
      expect(apiClientCamion.ultimaComunaIdServicioRetiro, isNull);
      expect(apiClientCamion.ultimaUbicacionServicioRetiro, const LatLng(-33.49, -70.63));
    });

    testWidgets('sin ubicacion ni comuna muestra el SnackBar', (tester) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      // Con permiso pero sin ninguna posicion en vivo todavia: el mapa se ve
      // (sin comuna elegida) y no hay desde donde buscar el camion.
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
        locationService: LocationServiceFalsa(
          permiso: LocationPermissionStatus.concedido,
          posicion: posicionDePrueba(),
        ),
      );
      final apiClientCamion = ApiClientFalso(servicioRetiro: _servicioSanJoaquin());

      await montarConCamion(tester, viewModel, apiClientCamion);
      await tester.tap(find.byKey(const Key('boton-camion')));
      await tester.pump();

      expect(
        find.text('Activa tu ubicación o elige una comuna para ver el camión.'),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('hoja-camion')), findsNothing);
      expect(apiClientCamion.vecesLlamadoObtenerServicioRetiro, 0);
    });

    const textoGlobo =
        'El camión de reciclaje aún no llega a esta comuna. ¡Estamos sumando comunas!';
    const globo = Key('globo-sin-camion');
    const verdeBotonCamion = Color(0xFF2F6B4F);

    // El anillo pulsante: un circulo con solo borde alrededor del boton.
    final anilloDelCamion = find.byWidgetPredicate(
      (w) =>
          w is DecoratedBox &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).shape == BoxShape.circle &&
          (w.decoration as BoxDecoration).border != null,
    );

    Color? fondoDelBotonCamion(WidgetTester tester) => tester
        .widget<FloatingActionButton>(find.byKey(const Key('boton-camion')))
        .backgroundColor;

    testWidgets('sin servicio el boton del camion queda gris y no pulsa', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(tester, viewModel, ApiClientFalso());
      await _elegirComunaEnElSelector(tester, _laFlorida.nombre);

      expect(fondoDelBotonCamion(tester), Colors.grey.shade300);
      expect(find.text(etiqueta), findsNothing);
      expect(anilloDelCamion, findsNothing);
      expect(
        find.byTooltip('El camión de reciclaje aún no llega a esta comuna'),
        findsOneWidget,
      );
    });

    testWidgets('el tour muestra Camion de reciclaje despues de Tu ubicacion', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(tester, viewModel, ApiClientFalso());
      await _elegirComunaEnElSelector(tester, _laFlorida.nombre);

      await tester.tap(find.byKey(const Key('tour-trigger-button')));
      await tester.pump();
      // Sin permiso, "Tu ubicacion" no se monta: tras "El mapa" sigue el camion.
      await tester.tap(find.byKey(const Key('tour-siguiente')));
      await tester.pump();

      expect(find.text('Camión de reciclaje'), findsOneWidget);
      expect(
        find.text(
          'Toca aquí para ver qué día pasa el camión por tu sector y por dónde recorre. '
          'Si está gris, el camión aún no llega a tu comuna.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('con error de red el boton queda normal', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(
        tester,
        viewModel,
        ApiClientFalso(excepcionServicioRetiro: const ReciclaiApiException('sin red')),
      );
      await _elegirComunaEnElSelector(tester, _laFlorida.nombre);

      expect(fondoDelBotonCamion(tester), verdeBotonCamion);
      expect(find.text(etiqueta), findsOneWidget);
      expect(anilloDelCamion, findsOneWidget);
    });

    testWidgets('tocar el boton gris muestra el globo con el texto y no abre la hoja', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
      );
      final apiClientCamion = ApiClientFalso();

      await montarConCamion(tester, viewModel, apiClientCamion);
      await _elegirComunaEnElSelector(tester, _laFlorida.nombre);
      final llamadasAntes = apiClientCamion.vecesLlamadoObtenerServicioRetiro;
      await tester.tap(find.byKey(const Key('boton-camion')));
      await tester.pump();

      expect(find.byKey(globo), findsOneWidget);
      expect(find.text(textoGlobo), findsOneWidget);
      expect(find.byKey(const Key('hoja-camion')), findsNothing);
      expect(apiClientCamion.vecesLlamadoObtenerServicioRetiro, llamadasAntes);
      // A la izquierda del boton y centrado en su alto.
      final rectGlobo = tester.getRect(find.byKey(globo));
      final rectBoton = tester.getRect(find.byKey(const Key('boton-camion')));
      // El boton visible mide 40 dentro de su area tactil de 48.
      expect(rectGlobo.right, lessThanOrEqualTo(rectBoton.left + 4));
      expect(rectGlobo.center.dy, moreOrLessEquals(rectBoton.center.dy, epsilon: 1));
      expect(rectGlobo.width, lessThanOrEqualTo(240 + 10));
    });

    testWidgets('el globo se cierra solo a los 4 segundos', (tester) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(tester, viewModel, ApiClientFalso());
      await _elegirComunaEnElSelector(tester, _laFlorida.nombre);
      await tester.tap(find.byKey(const Key('boton-camion')));
      await tester.pump();
      expect(find.byKey(globo), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));

      expect(find.byKey(globo), findsNothing);
    });

    testWidgets('tocar otra vez el boton gris reinicia los 4 segundos', (tester) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(tester, viewModel, ApiClientFalso());
      await _elegirComunaEnElSelector(tester, _laFlorida.nombre);
      await tester.tap(find.byKey(const Key('boton-camion')));
      await tester.pump(const Duration(seconds: 3));
      await tester.tap(find.byKey(const Key('boton-camion')));
      await tester.pump(const Duration(seconds: 3));

      expect(find.byKey(globo), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(globo), findsNothing);
    });

    testWidgets('tocar el globo o el mapa lo cierra', (tester) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(tester, viewModel, ApiClientFalso());
      await _elegirComunaEnElSelector(tester, _laFlorida.nombre);
      await tester.tap(find.byKey(const Key('boton-camion')));
      await tester.pump();
      await tester.tap(find.byKey(globo));
      await tester.pump();
      expect(find.byKey(globo), findsNothing);

      await tester.tap(find.byKey(const Key('boton-camion')));
      await tester.pump();
      expect(find.byKey(globo), findsOneWidget);
      // Esquina inferior izquierda del mapa: lejos del globo y del marcador.
      final mapa = tester.getRect(find.byType(FlutterMap));
      await tester.tapAt(mapa.bottomLeft + const Offset(40, -150));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(globo), findsNothing);
    });

    testWidgets('elegir una comuna vuelve a consultar con comunaId', (tester) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final controlador = StreamController<Position>.broadcast();
      addTearDown(controlador.close);
      final viewModel = conUbicacionEnVivo(controlador, comunas: [_sanJoaquin]);
      await viewModel.iniciar();
      controlador.add(posicionDePrueba(latitude: -33.49, longitude: -70.63));
      final apiClientCamion = ApiClientFalso();

      await montarConCamion(tester, viewModel, apiClientCamion, iniciarAlMontar: false);
      expect(apiClientCamion.vecesLlamadoObtenerServicioRetiro, 1);
      expect(apiClientCamion.ultimaUbicacionServicioRetiro, const LatLng(-33.49, -70.63));

      await _elegirComunaEnElSelector(tester, _sanJoaquin.nombre);

      expect(apiClientCamion.vecesLlamadoObtenerServicioRetiro, 2);
      expect(apiClientCamion.ultimaComunaIdServicioRetiro, '13129');
    });

    testWidgets('moverse menos de 1 km sin comuna no vuelve a consultar; mas de 1 km si', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final controlador = StreamController<Position>.broadcast();
      addTearDown(controlador.close);
      final viewModel = conUbicacionEnVivo(controlador);
      await viewModel.iniciar();
      controlador.add(posicionDePrueba(latitude: -33.49, longitude: -70.63));
      final apiClientCamion = ApiClientFalso();

      await montarConCamion(tester, viewModel, apiClientCamion, iniciarAlMontar: false);
      expect(apiClientCamion.vecesLlamadoObtenerServicioRetiro, 1);

      // ~500 m al sur.
      controlador.add(posicionDePrueba(latitude: -33.4945, longitude: -70.63));
      await tester.pumpAndSettle();
      expect(apiClientCamion.vecesLlamadoObtenerServicioRetiro, 1);

      // ~1,1 km al sur del punto consultado.
      controlador.add(posicionDePrueba(latitude: -33.50, longitude: -70.63));
      await tester.pumpAndSettle();
      expect(apiClientCamion.vecesLlamadoObtenerServicioRetiro, 2);
      expect(apiClientCamion.ultimaUbicacionServicioRetiro, const LatLng(-33.50, -70.63));
    });

    testWidgets('sin comuna, la primera posicion en vivo consulta', (tester) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final controlador = StreamController<Position>.broadcast();
      addTearDown(controlador.close);
      final viewModel = conUbicacionEnVivo(controlador);
      await viewModel.iniciar();
      final apiClientCamion = ApiClientFalso();

      await montarConCamion(tester, viewModel, apiClientCamion, iniciarAlMontar: false);
      expect(apiClientCamion.vecesLlamadoObtenerServicioRetiro, 0);

      controlador.add(posicionDePrueba(latitude: -33.49, longitude: -70.63));
      await tester.pumpAndSettle();

      expect(apiClientCamion.vecesLlamadoObtenerServicioRetiro, 1);
      expect(apiClientCamion.ultimaUbicacionServicioRetiro, const LatLng(-33.49, -70.63));
    });

    testWidgets('con comuna elegida moverse no vuelve a consultar', (tester) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final controlador = StreamController<Position>.broadcast();
      addTearDown(controlador.close);
      final viewModel = conUbicacionEnVivo(controlador, comunas: [_sanJoaquin]);
      await viewModel.iniciar();
      controlador.add(posicionDePrueba(latitude: -33.49, longitude: -70.63));
      final apiClientCamion = ApiClientFalso();

      await montarConCamion(tester, viewModel, apiClientCamion, iniciarAlMontar: false);
      await _elegirComunaEnElSelector(tester, _sanJoaquin.nombre);
      final llamadas = apiClientCamion.vecesLlamadoObtenerServicioRetiro;

      // ~5 km al sur.
      controlador.add(posicionDePrueba(latitude: -33.535, longitude: -70.63));
      await tester.pumpAndSettle();

      expect(apiClientCamion.vecesLlamadoObtenerServicioRetiro, llamadas);
    });

    testWidgets('si la comuna pasa a tener servicio el globo se cierra y el boton vuelve a ser normal', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_laFlorida, _sanJoaquin], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(tester, viewModel, _ApiCamionSoloSanJoaquin());
      await _elegirComunaEnElSelector(tester, _laFlorida.nombre);
      await tester.tap(find.byKey(const Key('boton-camion')));
      await tester.pump();
      expect(find.byKey(globo), findsOneWidget);
      expect(fondoDelBotonCamion(tester), Colors.grey.shade300);

      await _elegirComunaEnElSelector(tester, _sanJoaquin.nombre);

      expect(find.byKey(globo), findsNothing);
      expect(fondoDelBotonCamion(tester), verdeBotonCamion);
    });

    testWidgets('al cambiar de comuna el boton vuelve a ser normal mientras se consulta', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_laFlorida, _sanJoaquin], puntosPorComuna: [_punto()]),
      );
      final apiClientCamion = _ApiCamionSanJoaquinPendiente();

      await montarConCamion(tester, viewModel, apiClientCamion);
      await _elegirComunaEnElSelector(tester, _laFlorida.nombre);
      await tester.tap(find.byKey(const Key('boton-camion')));
      await tester.pump();
      expect(fondoDelBotonCamion(tester), Colors.grey.shade300);
      expect(find.byKey(globo), findsOneWidget);

      await _elegirComunaEnElSelector(tester, _sanJoaquin.nombre);

      expect(apiClientCamion.sanJoaquin.isCompleted, isFalse);
      expect(fondoDelBotonCamion(tester), verdeBotonCamion);
      expect(find.byKey(globo), findsNothing);

      apiClientCamion.sanJoaquin.complete(null);
      await tester.pumpAndSettle();
      expect(fondoDelBotonCamion(tester), Colors.grey.shade300);
    });

    testWidgets('en una comuna sin servicio el primer uso no marca el camion como visto', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_laFlorida], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(tester, viewModel, ApiClientFalso());
      await _elegirComunaEnElSelector(tester, _laFlorida.nombre);
      await tester.tap(find.byKey(const Key('boton-camion')));
      await tester.pump();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('camion_visto'), isNull);
    });

    // El controlador del pulso es de _BotonCamion (privada): se lee por
    // dynamic porque hasRunningAnimations lo ensucian otras animaciones.
    bool pulsoDelCamionAnimando(WidgetTester tester) {
      final boton = tester.widget(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == '_BotonCamion'),
      );
      return (boton as dynamic).pulso.isAnimating as bool;
    }

    testWidgets('en una comuna sin servicio el pulso del primer uso no corre; al pasar a una con servicio vuelve', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_laFlorida, _sanJoaquin], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(tester, viewModel, _ApiCamionSoloSanJoaquin(), animar: true);
      await elegirComuna(tester, _laFlorida.nombre);
      await tester.pump(const Duration(seconds: 1));
      expect(fondoDelBotonCamion(tester), Colors.grey.shade300);
      expect(pulsoDelCamionAnimando(tester), isFalse);

      await elegirComuna(tester, _sanJoaquin.nombre);
      await tester.pump(const Duration(seconds: 1));
      expect(fondoDelBotonCamion(tester), verdeBotonCamion);
      expect(pulsoDelCamionAnimando(tester), isTrue);
    });

    const capaDelContorno = ValueKey('contorno-del-camion');
    const capaDeNumeros = ValueKey('numeros-del-camion');

    List<Polyline> lineasDelContorno(WidgetTester tester) =>
        tester.widget<PolylineLayer>(find.byKey(capaDelContorno)).polylines;

    Future<void> abrirHoja(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('boton-camion')));
      // Deja que llegue el servicio y arranque el trazo.
      await tester.pump();
      await tester.pump();
    }

    Future<void> cerrarHoja(WidgetTester tester) async {
      Navigator.of(tester.element(find.byKey(const Key('hoja-camion')))).pop();
      await asentar(tester);
    }

    testWidgets('con la hoja abierta se dibuja el contorno verde de la zona, sin relleno', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_sanJoaquin], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(
        tester,
        viewModel,
        ApiClientFalso(servicioRetiro: _servicioConTramos()),
        animar: true,
      );
      await elegirComuna(tester, _sanJoaquin.nombre);
      expect(find.byKey(capaDelContorno), findsNothing);

      await abrirHoja(tester);
      await asentar(tester);

      expect(find.byKey(capaDelContorno), findsOneWidget);
      expect(find.byKey(const ValueKey('zona-del-camion')), findsNothing);
      expect(find.byKey(const ValueKey('tramos-del-camion')), findsNothing);
      expect(find.byType(PolygonLayer), findsNothing);
      final linea = lineasDelContorno(tester).single;
      expect(linea.points, _cerrado(_anilloSanJoaquin));
      expect(linea.color, colorVerdeLogo);
      expect(linea.strokeWidth, 5);
      expect(linea.borderColor, Colors.white);
      expect(linea.borderStrokeWidth, 1.5);

      expect(find.byKey(capaDeNumeros), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('numero-calle-1')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      // La calle 2 no tiene tramo: sigue en la lista, pero sin numero en el mapa.
      expect(find.byKey(const Key('numero-calle-2')), findsNothing);
      expect(find.text('Lo Ovalle'), findsOneWidget);

      await cerrarHoja(tester);

      expect(find.byKey(const Key('hoja-camion')), findsNothing);
      expect(find.byKey(capaDelContorno), findsNothing);
      expect(find.byKey(capaDeNumeros), findsNothing);
      expect(find.byKey(const Key('numero-calle-1')), findsNothing);
    });

    testWidgets('el contorno se traza de a poco desde el primer punto del anillo', (tester) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_sanJoaquin], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(
        tester,
        viewModel,
        ApiClientFalso(servicioRetiro: _servicioSanJoaquin()),
        animar: true,
      );
      await elegirComuna(tester, _sanJoaquin.nombre);
      await abrirHoja(tester);
      await tester.pump(const Duration(milliseconds: 100));

      final parcial = lineasDelContorno(tester).single.points;
      expect(parcial.first, _anilloSanJoaquin.first);
      expect(_largo(parcial), lessThan(_largo(_cerrado(_anilloSanJoaquin))));

      await asentar(tester);

      expect(lineasDelContorno(tester).single.points, _cerrado(_anilloSanJoaquin));
    });

    testWidgets('cada numero aparece cuando la linea llega a su calle', (tester) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_sanJoaquin], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(
        tester,
        viewModel,
        ApiClientFalso(servicioRetiro: _servicioConCallesEnElBorde()),
        animar: true,
      );
      await elegirComuna(tester, _sanJoaquin.nombre);
      await abrirHoja(tester);
      // Mitad de los 1800 ms: con easeInOut, la mitad del perimetro.
      await tester.pump(const Duration(milliseconds: 900));

      final mitad = _largo(lineasDelContorno(tester).single.points);
      expect(mitad, closeTo(_largo(_cerrado(_anilloSanJoaquin)) / 2, 0.006));
      expect(find.byKey(const Key('numero-calle-1')), findsOneWidget);
      expect(find.byKey(const Key('numero-calle-2')), findsNothing);

      await asentar(tester);

      expect(find.byKey(const Key('numero-calle-1')), findsOneWidget);
      expect(find.byKey(const Key('numero-calle-2')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('numero-calle-2')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('sin animaciones el contorno y los numeros aparecen completos de una vez', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_sanJoaquin], puntosPorComuna: [_punto()]),
      );

      await montarConCamion(
        tester,
        viewModel,
        ApiClientFalso(servicioRetiro: _servicioConCallesEnElBorde()),
        animar: true,
        sinAnimaciones: true,
      );
      await elegirComuna(tester, _sanJoaquin.nombre);
      await abrirHoja(tester);

      expect(lineasDelContorno(tester).single.points, _cerrado(_anilloSanJoaquin));
      expect(find.byKey(const Key('numero-calle-1')), findsOneWidget);
      expect(find.byKey(const Key('numero-calle-2')), findsOneWidget);

      await asentar(tester);
      await cerrarHoja(tester);

      expect(find.byKey(capaDelContorno), findsNothing);
      expect(find.byKey(capaDeNumeros), findsNothing);
    });

    testWidgets('cambiar de dia vuelve a trazar el contorno de la nueva zona', (tester) async {
      SharedPreferences.setMockInitialValues({'camion_visto': true});
      final viewModel = sinPermiso(
        ApiClientFalso(comunas: [_sanJoaquin], puntosPorComuna: [_punto()]),
      );
      final anilloMartes = _servicioConDosDias().zonas.last.poligonos.single;

      await montarConCamion(
        tester,
        viewModel,
        ApiClientFalso(servicioRetiro: _servicioConDosDias()),
        animar: true,
      );
      await elegirComuna(tester, _sanJoaquin.nombre);
      await abrirHoja(tester);
      await asentar(tester);
      expect(lineasDelContorno(tester).single.points, _cerrado(_anilloSanJoaquin));

      await tester.tap(find.byKey(const Key('chip-dia-martes')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final parcial = lineasDelContorno(tester).single.points;
      expect(parcial.first, anilloMartes.first);
      expect(_largo(parcial), lessThan(_largo(_cerrado(anilloMartes))));

      await asentar(tester);

      expect(lineasDelContorno(tester).single.points, _cerrado(anilloMartes));
    });

    testWidgets(
      'los puntos se ocultan mientras la hoja esta abierta y vuelven al cerrarla',
      (tester) async {
        SharedPreferences.setMockInitialValues({'camion_visto': true});
        final viewModel = sinPermiso(
          ApiClientFalso(comunas: [_sanJoaquin], puntosPorComuna: [_punto()]),
        );

        await montarConCamion(
          tester,
          viewModel,
          ApiClientFalso(servicioRetiro: _servicioSanJoaquin()),
        );
        await _elegirComunaEnElSelector(tester, _sanJoaquin.nombre);
        const capaDePuntos = ValueKey('puntos-de-reciclaje');
        expect(find.byKey(capaDePuntos), findsOneWidget);

        await tester.tap(find.byKey(const Key('boton-camion')));
        await tester.pumpAndSettle();

        expect(find.byKey(capaDePuntos), findsNothing);

        Navigator.of(tester.element(find.byKey(const Key('hoja-camion')))).pop();
        await tester.pumpAndSettle();

        expect(find.byKey(capaDePuntos), findsOneWidget);
      },
    );
  });

  group('la camara no salta sola', () {
    RecyclingPoint puntoLejano() => RecyclingPoint(
          id: '2',
          nombre: 'Punto Limpio B',
          direccion: 'Otra direccion 456',
          ubicacion: const LatLng(-33.60, -70.70),
          tipo: 'punto_limpio',
          materiales: const ['plastico'],
          horario: null,
          esEmpresa: false,
          sitioWeb: null,
          confianza: 'media',
        );

    testWidgets(
      'la recarga de puntos por movimiento no mueve la camara que el usuario dejo en otro lado',
      (tester) async {
        final controlador = StreamController<Position>.broadcast();
        addTearDown(controlador.close);
        var reloj = DateTime(2026, 1, 1, 12);
        final viewModel = MapViewModel(
          apiClient: ApiClientFalso(
            resultadoCercanosPorLlamada: (n) =>
                n == 1 ? Covered([_punto()]) : Covered([puntoLejano()]),
          ),
          locationService: LocationServiceFalsa(
            permiso: LocationPermissionStatus.concedido,
            posicion: posicionDePrueba(),
            streamDePosicion: controlador.stream,
          ),
          ahora: () => reloj,
        );

        await tester.pumpWidget(
          MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
        );
        await tester.pumpAndSettle();

        final controller = tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
        const dondeMiraElUsuario = LatLng(-33.45, -70.66);
        controller.move(dondeMiraElUsuario, 15);
        await tester.pump();

        reloj = reloj.add(const Duration(seconds: 31));
        controlador.add(posicionDePrueba(latitude: -33.60, longitude: -70.70));
        await tester.pumpAndSettle();

        expect((viewModel.cuerpo as ConDatos).puntos.map((p) => p.id), ['2']);
        expect(controller.camera.center, dondeMiraElUsuario);
        expect(controller.camera.zoom, 15);
      },
    );

    testWidgets(
      'con un filtro de materiales activo, cualquier aviso del view model no recentra la camara',
      (tester) async {
        final viewModel = MapViewModel(
          apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
          locationService: LocationServiceFalsa(
            permiso: LocationPermissionStatus.concedido,
            posicion: posicionDePrueba(),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
        );
        await tester.pumpAndSettle();
        viewModel.aplicarFiltroMateriales({'plastico'});
        await tester.pumpAndSettle();

        final controller = tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
        const dondeMiraElUsuario = LatLng(-33.45, -70.66);
        controller.move(dondeMiraElUsuario, 15);
        await tester.pump();

        // Un aviso cualquiera (p. ej. descartar el toast) reconstruye la vista
        // y vuelve a filtrar la lista de puntos.
        viewModel.descartarAviso();
        await tester.pumpAndSettle();

        expect(controller.camera.center, dondeMiraElUsuario);
      },
    );
  });

  group('modo seguimiento', () {
    Future<(MapViewModel, StreamController<Position>, MapController)> abrirMapa(
      WidgetTester tester,
    ) async {
      final controlador = StreamController<Position>.broadcast();
      addTearDown(controlador.close);
      final viewModel = MapViewModel(
        apiClient: ApiClientFalso(resultadoCercanos: Covered([_punto()])),
        locationService: LocationServiceFalsa(
          permiso: LocationPermissionStatus.concedido,
          posicion: posicionDePrueba(),
          streamDePosicion: controlador.stream,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(home: TickerMode(enabled: false, child: MapView(viewModel: viewModel))),
      );
      await tester.pumpAndSettle();
      final controller = tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
      return (viewModel, controlador, controller);
    }

    Future<void> moverseA(
      WidgetTester tester,
      StreamController<Position> controlador,
      LatLng destino,
    ) async {
      controlador.add(posicionDePrueba(latitude: destino.latitude, longitude: destino.longitude));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('sin tocar mi ubicacion, moverse no mueve la camara', (tester) async {
      final (_, controlador, controller) = await abrirMapa(tester);
      final antes = controller.camera.center;

      await moverseA(tester, controlador, const LatLng(-33.53, -70.61));

      expect(controller.camera.center, antes);
    });

    testWidgets('tras tocar mi ubicacion, la camara sigue cada nueva posicion', (tester) async {
      final (_, controlador, controller) = await abrirMapa(tester);
      await moverseA(tester, controlador, const LatLng(-33.53, -70.61));
      await tester.tap(find.byKey(const Key('boton-mi-ubicacion')));
      await tester.pump();

      await moverseA(tester, controlador, const LatLng(-33.54, -70.62));
      expect(controller.camera.center, const LatLng(-33.54, -70.62));

      await moverseA(tester, controlador, const LatLng(-33.55, -70.63));
      expect(controller.camera.center, const LatLng(-33.55, -70.63));
      expect(
        find.byTooltip('Siguiendo tu ubicación'),
        findsOneWidget,
      );
    });

    testWidgets('mover el mapa con el dedo deja de seguir', (tester) async {
      final (_, controlador, controller) = await abrirMapa(tester);
      await moverseA(tester, controlador, const LatLng(-33.53, -70.61));
      await tester.tap(find.byKey(const Key('boton-mi-ubicacion')));
      await tester.pump();

      await tester.drag(find.byType(FlutterMap), const Offset(-150, 0));
      await tester.pumpAndSettle();
      final trasArrastrar = controller.camera.center;

      await moverseA(tester, controlador, const LatLng(-33.56, -70.64));
      expect(controller.camera.center, trasArrastrar);
      expect(find.byTooltip('Centrar en mi ubicación'), findsOneWidget);
    });

    testWidgets('elegir una comuna deja de seguir', (tester) async {
      final (viewModel, controlador, controller) = await abrirMapa(tester);
      await moverseA(tester, controlador, const LatLng(-33.53, -70.61));
      await tester.tap(find.byKey(const Key('boton-mi-ubicacion')));
      await tester.pump();

      await viewModel.seleccionarComuna(_sanJoaquin.id);
      await tester.pumpAndSettle();
      final trasElegir = controller.camera.center;

      await moverseA(tester, controlador, const LatLng(-33.56, -70.64));
      expect(controller.camera.center, trasElegir);
    });
  });
}
