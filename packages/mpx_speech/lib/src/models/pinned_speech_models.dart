// Written by tool/pin_models.dart; do not edit.
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_speech/src/models/speech_model_file.dart';

/// The models that are known without asking anybody: files of a public
/// repository at one revision, each with its size and hash.
abstract final class PinnedSpeechModels {
  /// The repository the files are in.
  static const String repository = 'TelegramMessenger/TinyASR';

  /// The revision of it they are taken from.
  static const String revision = '688bb321efd4609a4ff1378647faba0a6ce4e48e';

  /// The files.
  static const List<SpeechModelFile> files = [
    SpeechModelFile(
      id: SpeechModelId('tinylid'),
      kind: SpeechModelKind.identifier,
      version: 10,
      size: 3877996,
      sha256: SpeechFileHash(
        '40237963d6012b31ac8a62a3efe887f0a1a1a07ed6dd99bf0b3e48b739029876',
      ),
      location: 'models/tinylid.bin.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('tinypar'),
      kind: SpeechModelKind.paragraphs,
      version: 10,
      size: 714826,
      sha256: SpeechFileHash(
        'cc84c450dd4e4fd84932e09f1e4154cced22ce2026a2e949d26ceeca072a4d50',
      ),
      location: 'models/tinypar.tpar.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('silero_vad'),
      kind: SpeechModelKind.detector,
      version: 10,
      size: 1936861,
      sha256: SpeechFileHash(
        '4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13',
      ),
      location: 'models/silero_vad.onnx.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('en-ru-uk'),
      kind: SpeechModelKind.recogniser,
      languages: [
        SpokenLanguage('en'),
        SpokenLanguage('ru'),
        SpokenLanguage('uk'),
      ],
      version: 10,
      size: 33400935,
      sha256: SpeechFileHash(
        '5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53',
      ),
      location: 'models/en-ru-uk.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('en-es-it-pt'),
      kind: SpeechModelKind.recogniser,
      languages: [
        SpokenLanguage('es'),
        SpokenLanguage('it'),
        SpokenLanguage('pt'),
      ],
      version: 10,
      size: 32201841,
      sha256: SpeechFileHash(
        '7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20',
      ),
      location: 'models/en-es-it-pt.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('fr-de'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('fr'), SpokenLanguage('de')],
      version: 10,
      size: 32274593,
      sha256: SpeechFileHash(
        'bad824503ae2250abab9004e36e863746e540209e01200a2294314e185a6b226',
      ),
      location: 'models/fr-de.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('pl-cs-sk'),
      kind: SpeechModelKind.recogniser,
      languages: [
        SpokenLanguage('pl'),
        SpokenLanguage('cs'),
        SpokenLanguage('sk'),
      ],
      version: 10,
      size: 31813763,
      sha256: SpeechFileHash(
        '66ecf9a7b787e9dc77e8b1eb56357e38f309101ea8c531825b34961f8da891fd',
      ),
      location: 'models/pl-cs-sk.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('nl-sv-no-da-is-af'),
      kind: SpeechModelKind.recogniser,
      languages: [
        SpokenLanguage('nl'),
        SpokenLanguage('sv'),
        SpokenLanguage('no-Bokmål'),
        SpokenLanguage('no-Nynorsk'),
        SpokenLanguage('da'),
        SpokenLanguage('is'),
        SpokenLanguage('af'),
      ],
      version: 10,
      size: 38278216,
      sha256: SpeechFileHash(
        'f3953e13b986071c11fc333ae6d9ca973fc0a67e9364fb5203e4ac7082e8d234',
      ),
      location: 'models/nl-sv-no-da-is-af.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('ro-sq'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('ro'), SpokenLanguage('sq')],
      version: 10,
      size: 36809390,
      sha256: SpeechFileHash(
        '3ded1e7a2330cf38ebabbf1521d90f91ab6f3c32fbf01be009910fc190546d91',
      ),
      location: 'models/ro-sq.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('hu-fi-et'),
      kind: SpeechModelKind.recogniser,
      languages: [
        SpokenLanguage('hu'),
        SpokenLanguage('fi'),
        SpokenLanguage('et'),
      ],
      version: 10,
      size: 37774766,
      sha256: SpeechFileHash(
        '1a9748a89206e1dd0d34111d36e9c26e6ce81118da9258287601adcaaebca353',
      ),
      location: 'models/hu-fi-et.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('el'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('el')],
      version: 10,
      size: 35845004,
      sha256: SpeechFileHash(
        'd3f8672c1908d2bcc34c92ee33b32ea89deea0c0e94559b923d5b4a7f3cc2361',
      ),
      location: 'models/el.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('bg-sr-hr-bs-sl-mk'),
      kind: SpeechModelKind.recogniser,
      languages: [
        SpokenLanguage('bg'),
        SpokenLanguage('sr'),
        SpokenLanguage('sr-Latn'),
        SpokenLanguage('hr'),
        SpokenLanguage('bs'),
        SpokenLanguage('sl'),
        SpokenLanguage('mk'),
      ],
      version: 10,
      size: 36792910,
      sha256: SpeechFileHash(
        '5a0818f88129b4ca15a6e5684901329a056661d9b8b8025d69ac8bb242d9d189',
      ),
      location: 'models/bg-sr-hr-bs-sl-mk.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('be'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('be')],
      version: 10,
      size: 36771925,
      sha256: SpeechFileHash(
        '550c75a2e67f7d9a8f9a294a30d174ea3d4e6823035ce7905581f034c406f744',
      ),
      location: 'models/be.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('lt-lv'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('lt'), SpokenLanguage('lv')],
      version: 10,
      size: 36807639,
      sha256: SpeechFileHash(
        '908d833e27a77289c20ff114b9567e45836d33eb7b79af037df649906b7d6991',
      ),
      location: 'models/lt-lv.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('hi-mr-ur'),
      kind: SpeechModelKind.recogniser,
      languages: [
        SpokenLanguage('hi'),
        SpokenLanguage('hi-Deva'),
        SpokenLanguage('mr'),
        SpokenLanguage('mr-Deva'),
        SpokenLanguage('ur'),
      ],
      version: 10,
      size: 31845582,
      sha256: SpeechFileHash(
        'e3e961db0dfb0fc7508b70015280a1e7aae97d5a458840ca08b7d475e59a94ed',
      ),
      location: 'models/hi-mr-ur.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('bn'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('bn')],
      version: 10,
      size: 35834382,
      sha256: SpeechFileHash(
        'acf676cdf33b97072f83224a5af7af105f1a4d86d7e448b6a4afc5d387cba791',
      ),
      location: 'models/bn.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('gu-bn-pa-si-or-as'),
      kind: SpeechModelKind.recogniser,
      languages: [
        SpokenLanguage('gu'),
        SpokenLanguage('pa'),
        SpokenLanguage('si'),
        SpokenLanguage('or'),
        SpokenLanguage('as'),
      ],
      version: 10,
      size: 38290793,
      sha256: SpeechFileHash(
        '5199fb8981ed019731d7baa1b078043607814b9c10ee76f0ef741a4583d9c83d',
      ),
      location: 'models/gu-bn-pa-si-or-as.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('ta-te-kn-ml'),
      kind: SpeechModelKind.recogniser,
      languages: [
        SpokenLanguage('ta'),
        SpokenLanguage('te'),
        SpokenLanguage('kn'),
        SpokenLanguage('ml'),
      ],
      version: 10,
      size: 38749394,
      sha256: SpeechFileHash(
        '650a602c38c3472f0edc7aed79419fa059dc1b8887dc2e49e2333503add04853',
      ),
      location: 'models/ta-te-kn-ml.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('zh'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('zh-Hans'), SpokenLanguage('zh-Hant')],
      version: 10,
      size: 37248428,
      sha256: SpeechFileHash(
        '533cd1ccf30fc6f4e0308dfa81f80f0323bacc51a927c1850a24e7a8e176bb59',
      ),
      location: 'models/zh.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('ja'),
      kind: SpeechModelKind.recogniser,
      languages: [
        SpokenLanguage('ja'),
        SpokenLanguage('ja-Hira'),
        SpokenLanguage('ja-Kana'),
      ],
      version: 10,
      size: 38764152,
      sha256: SpeechFileHash(
        'a45ae9ceefd835f445129186d305162ee40a2c7603b2c8bd762e4a51cbb303d7',
      ),
      location: 'models/ja.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('yue'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('yue')],
      version: 10,
      size: 39728127,
      sha256: SpeechFileHash(
        '8e7cce5aed5c546930259bb7f0eb5073b72194c2a403775b5b30e00c32fec29e',
      ),
      location: 'models/yue.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('ko'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('ko')],
      version: 10,
      size: 37771646,
      sha256: SpeechFileHash(
        '90628502ceb88b0d06f7d47a0d01f2a2c5be7ff5df940050c8a58837396a24f0',
      ),
      location: 'models/ko.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('ar'),
      kind: SpeechModelKind.recogniser,
      languages: [
        SpokenLanguage('ar'),
        SpokenLanguage('ar-EG'),
        SpokenLanguage('ar-Levantine'),
        SpokenLanguage('ar-Gulf'),
        SpokenLanguage('ar-IQ'),
        SpokenLanguage('ar-MA'),
        SpokenLanguage('ar-DZ'),
        SpokenLanguage('ar-TN'),
        SpokenLanguage('ar-LY'),
        SpokenLanguage('ar-SD'),
        SpokenLanguage('ar-YE'),
        SpokenLanguage('ar-MR'),
      ],
      version: 10,
      size: 31288180,
      sha256: SpeechFileHash(
        'ab77dcb6a17fd2b4b0d0ecf1534f6b1147ab28dbabcd6e5a4c4340bdd5eeb4e3',
      ),
      location: 'models/ar.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('fa'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('fa')],
      version: 10,
      size: 35815690,
      sha256: SpeechFileHash(
        '88dce8f9af55e337f325834222808017fe5764a35e5a8ac52375b4779808e71f',
      ),
      location: 'models/fa.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('am'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('am')],
      version: 10,
      size: 36730123,
      sha256: SpeechFileHash(
        '51a75b6df8bdc1b1d220015c5a9849499dfe63b8e1c59b7e9d4fa5777f6bb827',
      ),
      location: 'models/am.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('ku'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('ku-Kurmanji'), SpokenLanguage('ku-Sorani')],
      version: 10,
      size: 36787158,
      sha256: SpeechFileHash(
        '142e1985f19571e75761fecd7d40d27d67f6c21090e4245cdebbb28205b08ae8',
      ),
      location: 'models/ku.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('he'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('he')],
      version: 10,
      size: 37799563,
      sha256: SpeechFileHash(
        'dcda824d137c690816796803af6dfccaab82beb3a1d9387e446803b12aa2d365',
      ),
      location: 'models/he.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('id-ms'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('id'), SpokenLanguage('ms')],
      version: 10,
      size: 31307736,
      sha256: SpeechFileHash(
        '5f4dc3a9a59b4ffbac3dfcef3cbd487c1859cb3967f38c1400e7a85230ae7eac',
      ),
      location: 'models/id-ms.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('vi'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('vi')],
      version: 10,
      size: 36794068,
      sha256: SpeechFileHash(
        '57435cb0ccc03aabd571b15fe550dcb5474f7abc75d4e7f541aaa7d5cf6d25fe',
      ),
      location: 'models/vi.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('th-lo'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('th'), SpokenLanguage('lo')],
      version: 10,
      size: 36804870,
      sha256: SpeechFileHash(
        '0293cfe94a3a344c308365e348570427d6436f7bcc737da961d69eedc4c2b7d8',
      ),
      location: 'models/th-lo.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('my'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('my')],
      version: 10,
      size: 35838550,
      sha256: SpeechFileHash(
        'd0deec7b8c745e5f66424c3b98e745d300b0c5f881372a040216dfcbdffda7ce',
      ),
      location: 'models/my.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('en-km'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('km')],
      version: 10,
      size: 30127841,
      sha256: SpeechFileHash(
        '3c967ecf85208ef859f8610084df306b844f01a82f072aeda1413f960774d590',
      ),
      location: 'models/en-km.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('tr-az'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('tr'), SpokenLanguage('az')],
      version: 10,
      size: 31313496,
      sha256: SpeechFileHash(
        '8c24de3262e4615cb0734a32be7ebf9e48eaddf60d9a9bfd4f95d16bb0691a78',
      ),
      location: 'models/tr-az.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('uz'),
      kind: SpeechModelKind.recogniser,
      languages: [
        SpokenLanguage('uz-Latn'),
        SpokenLanguage('uz-Latin-Russian'),
        SpokenLanguage('uz-Cyrl'),
      ],
      version: 10,
      size: 34192838,
      sha256: SpeechFileHash(
        '28593eb4d94907077162a508c3953913e25ee1ae7e1c49888812e86e4a955546',
      ),
      location: 'models/uz.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('kk-ky'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('kk'), SpokenLanguage('ky')],
      version: 10,
      size: 37766858,
      sha256: SpeechFileHash(
        '9af0bc3bb49824d7c5e02a9f81118b19d5d8984af75479a8ab18e8e0ccc7bd12',
      ),
      location: 'models/kk-ky.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('tg'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('tg')],
      version: 10,
      size: 36742394,
      sha256: SpeechFileHash(
        '362f72d70df36b7c7dfeb78b440165d2c3035468dcb39eed0997aa371ebe2f69',
      ),
      location: 'models/tg.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('tk'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('tk')],
      version: 10,
      size: 36778359,
      sha256: SpeechFileHash(
        '17c8a03f92f6a80f3d20536fea81b685b8fe801f7b2226c767cf0f27fb27c967',
      ),
      location: 'models/tk.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('mn'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('mn')],
      version: 10,
      size: 36715471,
      sha256: SpeechFileHash(
        '4ad0c074a4996f2e7de27a96504b5967fb53dc218b1c701c7c7b34d87f50f295',
      ),
      location: 'models/mn.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('tt-ba'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('tt'), SpokenLanguage('ba')],
      version: 10,
      size: 37754681,
      sha256: SpeechFileHash(
        '3417ec872ce7cd9fff0935534a01d788d05b66d5c3e1b6c84f2b46d020442052',
      ),
      location: 'models/tt-ba.tzf.gz',
    ),
    SpeechModelFile(
      id: SpeechModelId('ka-hy'),
      kind: SpeechModelKind.recogniser,
      languages: [SpokenLanguage('ka'), SpokenLanguage('hy')],
      version: 10,
      size: 36813389,
      sha256: SpeechFileHash(
        '28977ea8f4dae34968e1bc8f717dc8c34773fdbad97e5991c4fa369e22e5d73b',
      ),
      location: 'models/ka-hy.tzf.gz',
    ),
  ];
}
