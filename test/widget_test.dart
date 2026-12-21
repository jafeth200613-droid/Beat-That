import 'package:flutter_test/flutter_test.dart';

import 'package:beat_that_es/main.dart';
import 'package:beat_that_es/update_service.dart';

void main() {
  const cartas = [
    Carta(
      id: 'equilibrio',
      categoria: 'Equilibrio',
      titulo: 'La moneda viajera',
      textoEn: 'Balance a coin on your forehead for ten seconds.',
      textoFr: 'Fais tenir une pièce sur ton front pendant dix secondes.',
      textoEs: 'Mantén una moneda en equilibrio.',
    ),
    Carta(
      id: 'punteria',
      categoria: 'Puntería',
      titulo: 'Aterrizaje perfecto',
      textoEn: 'Toss a paper ball into a cup from three steps away.',
      textoFr: 'Lance une boule de papier dans un gobelet à trois pas.',
      textoEs: 'Encesta una bola de papel.',
    ),
  ];

  test('encuentra una carta en inglés aunque el OCR confunda caracteres', () {
    final carta = buscarCarta(
      'Balance a co1n on your forehead for ten seconds',
      cartas,
    );

    expect(carta?.id, 'equilibrio');
  });

  test('encuentra una carta francesa con acentos y errores de lectura', () {
    final carta = buscarCarta(
      'Fais tenir une piece sur ton front pendant dix secondes',
      cartas,
    );

    expect(carta?.id, 'equilibrio');
  });

  test('no asigna una carta cuando el texto no se parece a ninguna', () {
    expect(buscarCarta('bonjour tout le monde', cartas), isNull);
  });

  test('detecta una versión más reciente ignorando la v inicial', () {
    expect(UpdateService.isNewerVersion('v1.2.0', '1.1.9'), isTrue);
  });

  test('no ofrece una versión igual, anterior o inválida', () {
    expect(UpdateService.isNewerVersion('1.0.0', '1.0.0'), isFalse);
    expect(UpdateService.isNewerVersion('0.9.9', '1.0.0'), isFalse);
    expect(UpdateService.isNewerVersion('latest', '1.0.0'), isFalse);
  });

  test('ordena correctamente versiones preliminares y estables', () {
    expect(
      UpdateService.isNewerVersion('1.0.0-beta.2', '1.0.0-beta.1'),
      isTrue,
    );
    expect(UpdateService.isNewerVersion('1.0.0', '1.0.0-rc.1'), isTrue);
    expect(UpdateService.isNewerVersion('1.0.0-beta.1', '1.0.0'), isFalse);
    expect(
      UpdateService.isNewerVersion('1.0.0-beta.10', '1.0.0-beta.2'),
      isTrue,
    );
    expect(
      UpdateService.isNewerVersion(
        '999999999999999999999999999999.0.0',
        '1.0.0',
      ),
      isTrue,
    );
  });
}
