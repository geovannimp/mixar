// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Portuguese (`pt`).
class AppLocalizationsPt extends AppLocalizations {
  AppLocalizationsPt([String locale = 'pt']) : super(locale);

  @override
  String get deckGridDownbeatBeforeStart =>
      'Avance a posição de reprodução para definir o primeiro tempo do compasso.';

  @override
  String get settingsSearchPlaceholder => 'Pesquisar configurações';

  @override
  String get settingsSearchClear => 'Limpar pesquisa';

  @override
  String settingsSearchResultsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count resultados',
      one: '1 resultado',
    );
    return '$_temp0';
  }

  @override
  String settingsSearchResultsSummary(int count, String query) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'De $count seções, para “$query”',
      one: 'De 1 seção, para “$query”',
    );
    return '$_temp0';
  }

  @override
  String get settingsSearchNoResults => 'Nenhuma configuração correspondente';

  @override
  String settingsSearchNoResultsFor(String query) {
    return 'Nenhuma configuração disponível para a sua pesquisa: \"$query\"';
  }

  @override
  String get settingsMenuGroupGeneral => 'Geral';

  @override
  String get settingsMenuGroupPlaying => 'Tocando';

  @override
  String get settingsMenuGroupSoundDevices => 'Som e dispositivos';

  @override
  String get settingsMenuGroupMusic => 'Música';

  @override
  String get settingsCollapseMenu => 'Recolher menu';

  @override
  String get settingsExpandMenu => 'Expandir menu';

  @override
  String get settingsLoading => 'Carregando configurações…';

  @override
  String get settingsSave => 'Salvar';

  @override
  String get settingsSaveAndRestart => 'Salvar e reiniciar';

  @override
  String get settingsSavingRestartsEngine =>
      'Salvar reinicia o mecanismo de áudio.';

  @override
  String settingsUnsavedChangesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count alterações não salvas',
      one: '1 alteração não salva',
    );
    return '$_temp0';
  }

  @override
  String get settingsBackToSettingsLabel => 'Configurações';

  @override
  String get settingsBackToSettingsSemantics => 'Voltar para Configurações';

  @override
  String get settingsBackToBoothLabel => 'Booth';

  @override
  String get settingsBackToBoothSemantics => 'Voltar para o Booth';

  @override
  String get settingsSaving => 'Salvando…';

  @override
  String get settingsSavedToast => 'Configurações salvas';

  @override
  String get settingsSavedNotAppliedToast =>
      'Configurações salvas, mas não aplicadas';

  @override
  String get settingsSaveFailedToast => 'Falha ao salvar';

  @override
  String get settingsUnsavedTitle => 'Configurações não salvas';

  @override
  String get settingsUnsavedBody => 'Salvar alterações antes de fechar?';

  @override
  String get settingsSectionUnsavedBody =>
      'Salvar alterações antes de sair desta seção?';

  @override
  String get settingsCancel => 'Cancelar';

  @override
  String get settingsDiscard => 'Descartar';

  @override
  String get commonLoading => 'Carregando…';

  @override
  String get commonTryAgain => 'Tentar novamente';

  @override
  String get commonSync => 'Sincronizar';

  @override
  String get commonClear => 'Limpar';

  @override
  String get commonUpdate => 'Atualizar';

  @override
  String get commonImport => 'Importar';

  @override
  String get commonNone => 'Nenhum';

  @override
  String get dialogRemoved => 'Removido';

  @override
  String get dialogStays => 'Mantido';

  @override
  String get settingsSectionAudio => 'Áudio';

  @override
  String get settingsSectionMixer => 'Mixer';

  @override
  String get settingsSectionWaveform => 'Forma de onda';

  @override
  String get settingsSectionDeck => 'Deck';

  @override
  String get settingsSectionUi => 'Interface';

  @override
  String get settingsSectionLayout => 'Layout';

  @override
  String get settingsSectionLibrary => 'Biblioteca';

  @override
  String get settingsSectionAnalysis => 'Análise';

  @override
  String get settingsAnalysisDescription =>
      'Análise offline: quanto áudio é escaneado e como o cue principal é detectado.';

  @override
  String get settingsAnalysisCueTitle => 'Detecção de cue';

  @override
  String get settingsAnalysisCueDescription =>
      'A análise define o cue da faixa no primeiro som. Um cue definido por você ou importado nunca é sobrescrito.';

  @override
  String get settingsAnalysisCueThreshold => 'Limiar de silêncio';

  @override
  String get settingsAnalysisCueThresholdHint =>
      'Áudio mais baixo que isso conta como silêncio; o cue é o primeiro frame acima do limiar.';

  @override
  String get settingsSectionIntegrations => 'Integrações';

  @override
  String get settingsSectionStorage => 'Armazenamento';

  @override
  String get settingsSectionSession => 'Sessão';

  @override
  String get settingsSectionControllers => 'Controladores';

  @override
  String get settingsSectionPrivacy => 'Privacidade';

  @override
  String get settingsPrivacyDescription =>
      'Inicializações do app e relatórios de erro.';

  @override
  String get settingsLayoutDescription =>
      'Quais painéis o mixer mostra, onde fica a forma de onda e como a biblioteca abre.';

  @override
  String get settingsLayoutPresetTitle => 'Predefinições';

  @override
  String get settingsLayoutPresetDescription =>
      'Define as opções abaixo. Ainda pode alterar cada uma.';

  @override
  String get settingsLayoutPreset => 'Predefinição';

  @override
  String get settingsLayoutPresetDesktop => 'Desktop';

  @override
  String get settingsLayoutPresetTablet => 'Tablet';

  @override
  String get settingsLayoutPresetMobile => 'Telemóvel';

  @override
  String get settingsLayoutPresetCustom => 'Personalizado';

  @override
  String get settingsLayoutPresetCustomSubtitle =>
      'Nenhuma predefinição corresponde aos painéis visíveis abaixo.';

  @override
  String get settingsLayoutMixerTitle => 'Mixer';

  @override
  String get settingsLayoutMixerDescription =>
      'Canais, faders e EQ entre os decks.';

  @override
  String get settingsLayoutMixerEnable => 'Mostrar faixa do mixer';

  @override
  String get settingsLayoutShowCrossfader => 'Crossfader';

  @override
  String get settingsLayoutMixerMeters => 'Medidores';

  @override
  String get settingsLayoutMixerMetersNone => 'Nenhum';

  @override
  String get settingsLayoutMixerMetersNoneSubtitle =>
      'Sem medidores nos decks; as colunas de canal dispensam a faixa do medidor.';

  @override
  String get settingsLayoutMixerMetersMono => 'Mono';

  @override
  String get settingsLayoutMixerMetersStereo => 'Estéreo';

  @override
  String get settingsLayoutMixerMetersMonoSubtitle =>
      'Uma escada por deck (máximo de esquerda/direita).';

  @override
  String get settingsLayoutMixerMetersStereoSubtitle =>
      'Escadas esquerda e direita separadas por deck.';

  @override
  String get settingsLayoutFxBarTitle => 'Beat FX';

  @override
  String get settingsLayoutFxBarDescription =>
      'Mostrado na barra superior. Os níveis ficam sempre lá.';

  @override
  String get settingsLayoutFxBarEnable => 'Mostrar Beat FX';

  @override
  String get settingsLayoutDeckCount => 'Layout dos decks';

  @override
  String get settingsLayoutDeckCountDescription =>
      'Quantos decks o mixer mostra. Alterar isso reinicia o mecanismo de áudio e recarrega as faixas.';

  @override
  String get settingsLayoutDeckCountDecks => 'Decks';

  @override
  String get settingsLayoutDeckCountTwo => '2 decks';

  @override
  String get settingsLayoutDeckCountFour => '4 decks';

  @override
  String get settingsLayoutWaveformTitle => 'Formas de onda';

  @override
  String get settingsLayoutWaveformDescription => 'Desligue para ocultar.';

  @override
  String get settingsLayoutWaveformPosition => 'Posição';

  @override
  String get settingsLayoutShowWaveform => 'Mostrar forma de onda';

  @override
  String get settingsLayoutWaveformTop => 'Em cima';

  @override
  String get settingsLayoutWaveformMiddleHorizontal => 'Meio horizontal';

  @override
  String get settingsLayoutWaveformMiddleVertical => 'Meio vertical';

  @override
  String get settingsLayoutWaveformBottom => 'Em baixo';

  @override
  String get settingsLayoutLibraryDrawerTitle => 'Biblioteca';

  @override
  String get settingsLayoutLibraryDrawerDescription =>
      'Fixa por baixo dos decks ou numa gaveta por cima.';

  @override
  String get settingsLayoutLibraryDrawerEnable => 'Biblioteca como gaveta';

  @override
  String get settingsLayoutLibraryDrawerPosition => 'Posição da gaveta';

  @override
  String get settingsLayoutLibraryDrawerLeft => 'Esquerda';

  @override
  String get settingsLayoutLibraryDrawerRight => 'Direita';

  @override
  String get settingsLayoutLibraryDrawerTop => 'Topo';

  @override
  String get settingsLayoutLibraryDrawerBottom => 'Inferior';

  @override
  String get settingsUiDescription =>
      'Tema, idioma, dicas ao passar o mouse e apresentação dos controles.';

  @override
  String get settingsUiChromeTitle => 'Idioma e dicas';

  @override
  String get settingsUiChromeDescription =>
      'Idioma da interface e dicas ao passar o mouse.';

  @override
  String get settingsUiThemeTitle => 'Tema';

  @override
  String get settingsUiThemeDescription => 'Brilho da janela do aplicativo.';

  @override
  String get settingsUiTheme => 'Tema';

  @override
  String get settingsUiThemeLight => 'Claro';

  @override
  String get settingsUiThemeDark => 'Escuro';

  @override
  String get settingsUiAccentColor => 'Cor de destaque';

  @override
  String get settingsUiAccentDescription =>
      'Botões, destaques e itens selecionados.';

  @override
  String get settingsUiAccentTeal => 'Turquesa';

  @override
  String get settingsUiAccentBlue => 'Azul';

  @override
  String get settingsUiAccentViolet => 'Violeta';

  @override
  String get settingsUiAccentOrange => 'Laranja';

  @override
  String get settingsUiAccentPink => 'Rosa';

  @override
  String get settingsUiLanguageLabel => 'Idioma';

  @override
  String get settingsSystemDefault => 'Padrão do sistema';

  @override
  String get settingsLanguageEn => 'English';

  @override
  String get settingsLanguagePtBr => 'Português (Brasil)';

  @override
  String get settingsShowTooltips => 'Mostrar dicas';

  @override
  String get settingsUiOnboardingTitle => 'Configuração inicial';

  @override
  String get settingsUiOnboardingDescription =>
      'Mostrar os passos de boas-vindas da próxima vez que o Mixar abrir.';

  @override
  String get settingsUiOnboardingNextRun =>
      'Mostrar configuração inicial na próxima abertura';

  @override
  String onboardingStepProgress(int index, int total) {
    return 'Passo $index de $total';
  }

  @override
  String get onboardingSkip => 'Pular configuração';

  @override
  String get onboardingBack => 'Voltar';

  @override
  String get onboardingNext => 'Continuar';

  @override
  String get onboardingLanguage => 'Idioma';

  @override
  String get onboardingLanguageSystem => 'Idioma do sistema';

  @override
  String get onboardingSaveFailedToast =>
      'Não foi possível salvar a configuração';

  @override
  String get onboardingWelcomeTitle => 'Bem-vindo ao Mixar';

  @override
  String get onboardingWelcomeBody =>
      'Só alguns passos para deixar o Mixar com o seu estilo.';

  @override
  String get onboardingAppearanceTitle => 'Deixe o app com a sua cara';

  @override
  String get onboardingAppearanceBody =>
      'Escolha um tema e uma cor de destaque. A aplicação inteira muda à medida que escolhe.';

  @override
  String get onboardingThemeSystem => 'Sistema';

  @override
  String get onboardingThemeSystemSubtitle => 'Segue o seu computador';

  @override
  String get onboardingThemeLight => 'Claro';

  @override
  String get onboardingThemeLightSubtitle => 'Para ambientes claros';

  @override
  String get onboardingThemeDark => 'Escuro';

  @override
  String get onboardingThemeDarkSubtitle => 'Para cabines escuras';

  @override
  String get onboardingLibraryTitle => 'Traga a sua música';

  @override
  String get onboardingLibraryTitleFound => 'Traga a sua biblioteca';

  @override
  String get onboardingLibraryBody =>
      'Escolha uma pasta de faixas. Os seus ficheiros nunca são movidos.';

  @override
  String get onboardingLibraryBodyFound =>
      'O Mixar encontrou música de outras aplicações de DJ. Importe-a para manter as suas playlists. Nenhum ficheiro é movido.';

  @override
  String get onboardingLibraryChooseFolder => 'Escolher uma pasta de música';

  @override
  String get onboardingLibraryImportSubtitle =>
      'Encontrada neste computador. Clique para importar.';

  @override
  String get onboardingLibraryFolderAlternative =>
      'A sua música está noutro local?';

  @override
  String get onboardingLibraryFolderAdded => 'Pasta adicionada';

  @override
  String get onboardingLibraryFolderFailed =>
      'Não foi possível adicionar essa pasta';

  @override
  String get onboardingLibraryAddingFolder => 'A adicionar pasta…';

  @override
  String get onboardingPrivacyTitle => 'Os seus dados, a sua escolha';

  @override
  String get onboardingPrivacyBody =>
      'Partilhar ajuda-nos a encontrar problemas e a melhorar o Mixar. Envia inicializações da aplicação e relatórios de erro. Os seus ficheiros de música nunca são enviados.';

  @override
  String get onboardingPrivacyShareNothingTitle => 'Não partilhar nada';

  @override
  String get onboardingPrivacyShareNothingSubtitle =>
      'Não são enviados dados de utilização nem relatórios de erro.';

  @override
  String get onboardingPrivacyShareAnonymousTitle =>
      'Partilhar dados da aplicação';

  @override
  String get onboardingPrivacyShareAnonymousSubtitle =>
      'Inicializações da aplicação e relatórios de erro.';

  @override
  String get onboardingPrivacyFootnote =>
      'Os seus ficheiros de música nunca são enviados e os caminhos absolutos dos ficheiros são removidos dos relatórios de erro. Pode alterar isto nas Configurações.';

  @override
  String get onboardingControllersTitle => 'Configure o seu controlador';

  @override
  String get onboardingControllersMappings =>
      'Os mapeamentos dos botões estão nas Configurações, em Controladores.';

  @override
  String get onboardingControllersTrustedSubtitle =>
      'De confiança. Liga-se sozinho.';

  @override
  String get onboardingControllersUntrustedSubtitle => 'Clique para confiar.';

  @override
  String get onboardingLibraryFolderHint =>
      'O Mixar lê os ficheiros onde estão.';

  @override
  String onboardingLibraryFolderReady(String name) {
    return '“$name” adicionada. Escolha outra pasta se quiser mais.';
  }

  @override
  String get libraryAudioAccessDenied =>
      'O Mixar precisa de acesso aos seus ficheiros de áudio para ler uma pasta. Permita o acesso à música para o Mixar nas definições do sistema e tente novamente.';

  @override
  String libraryFolderImportEmpty(String name) {
    return 'Nenhum ficheiro de áudio encontrado em “$name”.';
  }

  @override
  String libraryFolderImportUnreadable(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Não foi possível ler $count ficheiros em “$name”.',
      one: 'Não foi possível ler 1 ficheiro em “$name”.',
    );
    return '$_temp0';
  }

  @override
  String get onboardingReadyTitle => 'Está tudo pronto';

  @override
  String get onboardingReadyBody =>
      'Três coisas a saber antes da sua primeira mixagem.';

  @override
  String get onboardingStart => 'Começar a mixar';

  @override
  String get onboardingTipLoadTitle => 'Carregue uma faixa';

  @override
  String get onboardingTipLoadBody =>
      'Arraste-a para um deck ou faça duplo clique nela.';

  @override
  String get onboardingTipAnalyzeTitle => 'A análise corre sozinha';

  @override
  String get onboardingTipAnalyzeBody =>
      'A batida, a tonalidade e o BPM são detetados por si.';

  @override
  String get onboardingTipSettingsTitle => 'Ajuste depois';

  @override
  String get onboardingTipSettingsBody =>
      'Tudo o que escolheu aqui também está nas Configurações.';

  @override
  String onboardingControllersDetected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count controladores encontrados. Confie nos que se devem ligar sozinhos da próxima vez.',
      one: 'Um controlador encontrado. Confie nele e ele liga-se sozinho da próxima vez.',
    );
    return '$_temp0';
  }

  @override
  String get onboardingFloatDecks => 'Dois decks';

  @override
  String get onboardingFloatWaveform => 'Forma de onda';

  @override
  String get onboardingFloatStems => 'Stems';

  @override
  String get onboardingFloatMixer => 'Mixer';

  @override
  String get onboardingFloatJog => 'Jog';

  @override
  String get onboardingFloatSync => 'Sync';

  @override
  String get onboardingFloatCue => 'Cue';

  @override
  String get onboardingFloatLoop => 'Loop';

  @override
  String get onboardingFloatFx => 'FX';

  @override
  String get onboardingFloatLibrary => 'Biblioteca';

  @override
  String get onboardingFloatBpm => 'BPM';

  @override
  String get onboardingFloatKeys => 'Tonalidades';

  @override
  String get onboardingFloatCues => 'Hot cues';

  @override
  String get onboardingFloatAnalyze => 'Analisar';

  @override
  String get settingsUiSelectStyle => 'Estilo do menu';

  @override
  String get settingsUiSelectStyleAuto => 'Automático';

  @override
  String get settingsUiSelectStyleDesktop => 'Desktop';

  @override
  String get settingsUiSelectStyleMobile => 'Mobile';

  @override
  String get settingsUiSelectStyleAutoSubtitle =>
      'Padrão da plataforma — SO desktop usa popovers, celulares usam diálogos.';

  @override
  String get settingsUiSelectStyleDesktopSubtitle =>
      'Popovers ancorados para seletores e menus ⋯.';

  @override
  String get settingsUiSelectStyleMobileSubtitle =>
      'Abre seletores e menus ⋯ em um diálogo.';

  @override
  String get settingsAudioDescription => 'Saída do engine e barramentos.';

  @override
  String get settingsAudioEngineTitle => 'Engine';

  @override
  String get settingsAudioEngineDescription => 'Resampler e tamanho do buffer.';

  @override
  String get settingsAudioSampleRate => 'Taxa de amostragem';

  @override
  String get settingsAudioSampleRateHint =>
      'O padrão do dispositivo segue a taxa em que o dispositivo de saída mixa.';

  @override
  String settingsAudioSampleRateHz(int rate) {
    return '$rate Hz';
  }

  @override
  String get settingsAudioSampleRateDeviceDefault => 'Padrão do dispositivo';

  @override
  String settingsAudioSampleRateDeviceDefaultWithRate(int rate) {
    return 'Padrão do dispositivo ($rate Hz)';
  }

  @override
  String get settingsAudioSampleRateLoading =>
      'Carregando taxas deste dispositivo…';

  @override
  String get settingsAudioResamplerQuality => 'Qualidade do resampler';

  @override
  String get settingsAudioResamplerLow => 'Baixa';

  @override
  String get settingsAudioResamplerMedium => 'Média';

  @override
  String get settingsAudioResamplerHigh => 'Alta';

  @override
  String get settingsAudioBufferSize => 'Tamanho do buffer';

  @override
  String get settingsAudioBufferSizeHint =>
      'Deve ser múltiplo de 64 frames (tamanho do chunk do mixer).';

  @override
  String settingsAudioBufferSizeSemantics(int frames) {
    return '$frames frames';
  }

  @override
  String get settingsAudioMasterBus => 'Barramento master';

  @override
  String get settingsAudioMasterBusDescription =>
      'Dispositivo de saída principal e canais.';

  @override
  String get settingsAudioPreviewBusTitle => 'Barramento de escuta';

  @override
  String get settingsAudioPreviewBusDescription => 'Saída de fones e cue.';

  @override
  String get settingsAudioPreviewBus => 'Ativar barramento de escuta';

  @override
  String settingsAudioControllerOverride(String controllerName) {
    return 'Substituído pelo mapeamento $controllerName';
  }

  @override
  String get settingsAudioDevice => 'Dispositivo';

  @override
  String settingsAudioDeviceLowQuality(String device) {
    return '$device — saída de baixa qualidade';
  }

  @override
  String get settingsAudioChannelMode => 'Modo de canal';

  @override
  String get settingsAudioStereoPair => 'Par stereo';

  @override
  String get settingsAudioMonoFold => 'Mono (somar L+R)';

  @override
  String get settingsAudioLeftChannel => 'Canal esquerdo';

  @override
  String get settingsAudioRightChannel => 'Canal direito';

  @override
  String get settingsAudioLoadingDevices => 'Carregando dispositivos…';

  @override
  String get settingsMixerDescription =>
      'Nivelamento de volume, roteamento do sampler e fallback de stems em tempo real.';

  @override
  String get settingsMixerNormalizerTitle => 'Normalizador de volume';

  @override
  String get settingsMixerNormalizerDescription =>
      'Alinha faixas analisadas a um volume alvo.';

  @override
  String get settingsMixerVolumeNormalizer => 'Normalizador de volume';

  @override
  String get settingsMixerTargetLufs => 'LUFS alvo';

  @override
  String get settingsMixerSamplerRoutingTitle => 'Roteamento do sampler';

  @override
  String get settingsMixerSamplerRoutingDescription =>
      'Onde os hits do sampler entram no caminho de sinal, em relação ao channel strip.';

  @override
  String get settingsMixerSamplerStripRoute => 'Rota do sampler no strip';

  @override
  String get settingsMixerSamplerStripBefore => 'Antes do channel strip';

  @override
  String get settingsMixerSamplerStripAfter => 'Depois do channel strip';

  @override
  String get settingsMixerCrossfaderTitle => 'Crossfader';

  @override
  String get settingsMixerCrossfaderDescription =>
      'A curva que o crossfader segue, além dos dois flags de performance. Alterar reinicia o motor de áudio.';

  @override
  String get settingsMixerCrossfaderCurve => 'Curva padrão';

  @override
  String get settingsMixerCrossfaderInvert => 'Inverter (trocar A e B)';

  @override
  String get settingsMixerCrossfaderDisable => 'Desativar o crossfader';

  @override
  String get settingsCrossfaderCurveConstantPower => 'Potência constante';

  @override
  String get settingsCrossfaderCurveLinear => 'Linear';

  @override
  String get settingsCrossfaderCurveFastCut => 'Corte rápido';

  @override
  String get settingsMixerRealtimeStemsTitle => 'Stems em tempo real';

  @override
  String get settingsMixerRealtimeStemsDescription =>
      'Separa faixas sem cache de stems durante a reprodução. Faixas com stems offline têm sempre prioridade.';

  @override
  String get settingsMixerRealtimeStemsNotRecommended => 'Não recomendado.';

  @override
  String get settingsMixerRealtimeStemsWarning =>
      'A qualidade é menor e usa um núcleo de CPU.';

  @override
  String get settingsMixerRealtimeStemsDeviceReady =>
      'Seu dispositivo é rápido o suficiente para este recurso, pode ativar.';

  @override
  String get settingsMixerRealtimeStemsDeviceTooSlow =>
      'Seu dispositivo é lento demais para este recurso; ativar não funcionaria.';

  @override
  String get settingsMixerRealtimeStemsRunBenchmark => 'Executar teste';

  @override
  String get settingsMixerRealtimeStemsRerunBenchmark =>
      'Executar teste novamente';

  @override
  String get settingsMixerRealtimeStemsBenchmarking => 'Testando…';

  @override
  String settingsMixerRealtimeStemsBenchmarkFailed(String error) {
    return 'Teste falhou: $error';
  }

  @override
  String get settingsWaveformDescription =>
      'RGB mistura grave/médio/agudo em uma cor. Filtrado empilha as três bandas.';

  @override
  String get settingsWaveformDisplayTitle => 'Exibição';

  @override
  String get settingsWaveformDisplayDescription =>
      'RGB mistura grave/médio/agudo em uma cor. Filtrado empilha as três bandas.';

  @override
  String get settingsWaveformDisplayMode => 'Modo de exibição';

  @override
  String get settingsWaveformModeRgb => 'RGB';

  @override
  String get settingsWaveformModeFiltered => 'Filtrado';

  @override
  String get settingsWaveformShapingTitle => 'Modelagem por EQ e ganho';

  @override
  String get settingsWaveformShapingDescription =>
      'Escala as barras da faixa com o gain do canal e o EQ do deck. Desligado mantém a forma de onda parada quando você os move.';

  @override
  String get settingsWaveformShapingEnable =>
      'Modelar a forma de onda com EQ e ganho';

  @override
  String get settingsDeckDescription =>
      'Comportamento padrão de jog, tempo, travão e sampler para novos decks.';

  @override
  String get settingsDeckJogTitle => 'Jog wheel';

  @override
  String get settingsDeckJogDescription =>
      'Padrões da política do prato superior (toque) e externo (freewheel).';

  @override
  String get settingsDeckTopJogMode => 'Modo do jog superior';

  @override
  String get settingsDeckOuterJogMode => 'Modo do jog externo';

  @override
  String get settingsDeckJogVinyl => 'Vinil (scratch)';

  @override
  String get settingsDeckJogPitchBend => 'Pitch bend';

  @override
  String get settingsDeckJogIgnore => 'Ignorar';

  @override
  String get settingsDeckTempoKeyTitle => 'Tempo e tom';

  @override
  String get settingsDeckTempoKeyDescription =>
      'Faixa padrão do pitch fader e key lock para novos decks.';

  @override
  String get settingsDeckDefaultTempoRange => 'Faixa de tempo padrão';

  @override
  String get settingsDeckDefaultKeyLock => 'Key lock padrão';

  @override
  String get settingsDeckDefaultKeyLockHint =>
      'Com ligado, só altera o tempo (time-stretch). Desligado = tempo de vinil.';

  @override
  String get settingsDeckKeyLock => 'Key lock';

  @override
  String get settingsDeckVinylBrakePause => 'Freio de vinil no pause';

  @override
  String get settingsDeckVinylBrakePauseHint =>
      'Pause desacelera o deck como toca-discos, em vez de cortar na hora.';

  @override
  String get settingsDeckVinylBrakePauseToggle => 'Frear no pause';

  @override
  String get settingsDeckVinylBrakeStopTime => 'Tempo de parada';

  @override
  String get settingsDeckVinylBrakeStopTimeHint =>
      'Quanto tempo o prato leva para parar após o pause.';

  @override
  String get settingsDeckEndWarning => 'Aviso de faixa acabando';

  @override
  String get settingsDeckEndWarningHint =>
      'Faz a waveform e os detalhes da faixa piscarem quando uma faixa tocando está perto do fim.';

  @override
  String get settingsDeckEndWarningWindow => 'Avisar antes do fim';

  @override
  String get settingsDeckEndWarningToggle => 'Piscar antes do fim da faixa';

  @override
  String get settingsDeckAutoCue => 'Cue automático';

  @override
  String get settingsDeckAutoCueHint =>
      'Ao carregar, posiciona o playhead no cue da faixa em vez do início do arquivo.';

  @override
  String get settingsDeckAutoCueToggle =>
      'Posicionar no cue da faixa ao carregar';

  @override
  String settingsDeckEndWarningSeconds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count segundos',
      one: '1 segundo',
    );
    return '$_temp0';
  }

  @override
  String settingsDeckEndWarningSecondsLabel(String seconds) {
    return '$seconds segundos';
  }

  @override
  String get settingsDeckFaderStart => 'Arranque pelo fader';

  @override
  String get settingsDeckFaderStartHint =>
      'Inicia ou pára a reprodução ao mover o fader do canal para longe ou de volta à base.';

  @override
  String get settingsDeckFaderStartToggle => 'Ativar arranque pelo fader';

  @override
  String get settingsDeckFaderStartThreshold => 'Limiar do fader';

  @override
  String get settingsDeckFaderStartThresholdHint =>
      'Quão alto o fader deve subir antes de contar como aberto.';

  @override
  String settingsDeckFaderStartThresholdPercent(int percent) {
    return '$percent %';
  }

  @override
  String get settingsDeckFaderStartOnNonZero => 'Quando o fader abre';

  @override
  String get settingsDeckFaderStartOnZero => 'Quando o fader fecha';

  @override
  String get settingsDeckFaderStartOnNonZeroPlay => 'Tocar';

  @override
  String get settingsDeckFaderStartOnNonZeroTogglePlay => 'Alternar reprodução';

  @override
  String get settingsDeckFaderStartOnNonZeroNothing => 'Nada';

  @override
  String get settingsDeckFaderStartOnZeroPause => 'Pausar';

  @override
  String get settingsDeckFaderStartOnZeroPauseAndCue =>
      'Pausar e voltar ao cue';

  @override
  String get settingsDeckFaderStartOnZeroNothing => 'Nada';

  @override
  String settingsStepperDecrease(String field) {
    return 'Diminuir $field';
  }

  @override
  String settingsStepperIncrease(String field) {
    return 'Aumentar $field';
  }

  @override
  String get settingsDeckSamplerTitle => 'Sampler';

  @override
  String get settingsDeckSamplerDescription =>
      'Modo de reprodução padrão para bancos herdados e banco padrão por deck.';

  @override
  String get settingsDeckSamplerPlayMode => 'Modo de reprodução do sampler';

  @override
  String get settingsDeckSamplerPlayOneshot => 'Oneshot';

  @override
  String get settingsDeckSamplerPlayHold => 'Hold';

  @override
  String get settingsDeckSamplerPlayLoop => 'Loop';

  @override
  String get settingsDeckDefaultSamplerBankA =>
      'Banco padrão do sampler no deck A';

  @override
  String get settingsDeckDefaultSamplerBankB =>
      'Banco padrão do sampler no deck B';

  @override
  String get settingsDeckDefaultSamplerBankC =>
      'Banco padrão do sampler no deck C';

  @override
  String get settingsDeckDefaultSamplerBankD =>
      'Banco padrão do sampler no deck D';

  @override
  String get settingsLayoutDeckCountRestartTitle => 'Alterar layout dos decks?';

  @override
  String get settingsLayoutDeckCountRestartBody =>
      'Alterar a quantidade de decks reinicia o mecanismo de áudio e recarrega as faixas. Faixas em decks removidos ao mudar para 2 decks não serão restauradas.';

  @override
  String get settingsLayoutDeckCountRestartConfirm => 'Reiniciar e aplicar';

  @override
  String get settingsLibraryListTitle => 'Lista da biblioteca';

  @override
  String get settingsLibraryListDescription =>
      'Como as faixas aparecem na tabela da biblioteca.';

  @override
  String get settingsLibraryDescription =>
      'Análise offline, metadados e exibição da lista.';

  @override
  String get settingsIntegrationsDescription =>
      'Leia a biblioteca e as definições de curvas de outra aplicação de DJ.';

  @override
  String get settingsLibraryAnalysisDescription =>
      'Quão profundamente a análise offline examina cada faixa.';

  @override
  String get settingsLibraryAnalysisQuality => 'Qualidade da análise';

  @override
  String get settingsLibraryAnalysisFast => 'Rápida';

  @override
  String get settingsLibraryAnalysisFastSubtitle =>
      'Analisa um trecho curto para varreduras rápidas da biblioteca.';

  @override
  String get settingsLibraryAnalysisPrecise => 'Precisa';

  @override
  String get settingsLibraryAnalysisPreciseSubtitle =>
      'Análise equilibrada para a maioria das bibliotecas.';

  @override
  String get settingsLibraryAnalysisComplete => 'Completa';

  @override
  String get settingsLibraryAnalysisCompleteSubtitle =>
      'Analisa a faixa inteira (mais lenta e precisa).';

  @override
  String get settingsLibraryTagWriteBackTitle => 'Tags dos arquivos';

  @override
  String get settingsLibraryTagWriteBackDescription =>
      'Quando ativado, analisar uma faixa ou salvar sua grade de batida pode gravar tags comuns, como BPM e tom. Em MP3, WAV e AIFF/AIFC, essas ações e alterações em hot cues, loops salvos ou na cor da faixa também podem atualizar tags Serato existentes para dados importados do arquivo. A análise ou o salvamento da grade de batida pode substituir o texto do Mixed In Key no comentário do arquivo. Editar apenas o comentário não altera o arquivo. Desativado por padrão. O Mixar não grava tags nos arquivos enquanto estiver desligado.';

  @override
  String get settingsLibraryTagWriteBack =>
      'Gravar metadados nas tags dos arquivos';

  @override
  String get settingsLibraryMusicalKeyTitle => 'Tom musical';

  @override
  String get settingsLibraryMusicalKeyDescription =>
      'Como os tons são rotulados e coloridos no deck e na tabela da biblioteca.';

  @override
  String get settingsLibraryKeyDisplayMode => 'Modo de exibição do tom';

  @override
  String get settingsLibraryKeyDisplayMusical => 'Musical';

  @override
  String get settingsLibraryKeyDisplayMusicalSubtitle =>
      'Nomes das notas no chip do deck e na coluna de tom — ex.: C, Am, F#m.';

  @override
  String get settingsLibraryKeyDisplayCamelot => 'Camelot';

  @override
  String get settingsLibraryKeyDisplayCamelotSubtitle =>
      'Códigos Mixed In Key — ex.: 8B (Dó maior), 8A (Lá menor), 11B.';

  @override
  String get settingsLibraryKeyColorMode => 'Modo de cor do tom';

  @override
  String get settingsLibraryKeyColorOff => 'Desligado';

  @override
  String get settingsLibraryKeyColorOffSubtitle =>
      'Rótulos de tom usam a cor de texto padrão em todo lugar.';

  @override
  String get settingsLibraryKeyColorAbsolute =>
      'Absoluto (círculo das quintas)';

  @override
  String get settingsLibraryKeyColorAbsoluteSubtitle =>
      'Cor fixa por tom na roda — maiores vivos, menores suaves (ex.: 8B forte, 8A mais suave).';

  @override
  String get settingsLibraryKeyColorHarmonic =>
      'Harmônico (deck em reprodução)';

  @override
  String get settingsLibraryKeyColorHarmonicSubtitle =>
      'Verde/amarelo em relação ao deck tocando — ex.: com 2A tocando, 1A/2A/3A/2B verdes, 1B/3B amarelos.';

  @override
  String get padStemsOffline => 'Offline';

  @override
  String get padStemsRealtime => 'Tempo real';

  @override
  String get settingsLibraryStemsTitle => 'Stems';

  @override
  String get settingsLibraryStemsDescription =>
      'Modelo e codec usados ao gravar caches de stems separados.';

  @override
  String get settingsLibraryStemFormat => 'Formato de stems';

  @override
  String get settingsLibraryStemModel => 'Modelo de stems';

  @override
  String get settingsLibraryStemOverlap => 'Sobreposição do SCNet';

  @override
  String get settingsLibraryStemOverlapHigh => 'Alta qualidade (75%)';

  @override
  String get settingsLibraryStemOverlapFast => 'Rápido (50%)';

  @override
  String get settingsLibraryStemOpus => 'Opus (160 kbps)';

  @override
  String get settingsLibraryStemFlac => 'FLAC (sem perda)';

  @override
  String get settingsLibraryDimPlayedTracks => 'Escurecer faixas já tocadas';

  @override
  String get settingsLibraryTrackRowLayout => 'Layout das linhas de faixa';

  @override
  String get settingsLibraryRowCompact => 'Compacto';

  @override
  String get settingsLibraryRowCompactSubtitle =>
      'Uma linha densa por faixa — cabe mais linhas na tela.';

  @override
  String get settingsLibraryRowComfortable => 'Confortável';

  @override
  String get settingsLibraryRowComfortableSubtitle =>
      'Duas linhas por faixa: título acima de artista, BPM, tom e duração.';

  @override
  String get settingsLibraryRowCards => 'Cartões';

  @override
  String get settingsLibraryRowCardsSubtitle =>
      'Uma grade de cartões com capa grande, BPM e tom.';

  @override
  String get settingsSessionDescription =>
      'Histórico de performance e limites de sessão.';

  @override
  String get settingsSessionHistoryTitle => 'Histórico de performance';

  @override
  String get settingsSessionHistoryDescription =>
      'Registra a reprodução dos decks em arquivos XSPF no suporte do app.';

  @override
  String get settingsSessionRecordHistory =>
      'Registrar histórico de performance';

  @override
  String get settingsSessionIdleTimeout => 'Tempo ocioso da sessão';

  @override
  String get settingsSessionIdleTimeoutHint =>
      'Fecha após esse tempo sem saída qualificada do deck.';

  @override
  String get settingsSessionMinPlayDuration => 'Duração mínima de reprodução';

  @override
  String get settingsSessionMinPlayDurationHint =>
      'Confirma entradas após essa quantidade de reprodução qualificada.';

  @override
  String get settingsSessionMinutes => 'minutos';

  @override
  String get settingsSessionSeconds => 'segundos';

  @override
  String get settingsSessionMinDeckVolume => 'Volume mínimo efetivo do deck';

  @override
  String settingsSessionPercentSemantics(int percent) {
    return '$percent por cento';
  }

  @override
  String get settingsStorageDescription =>
      'Uso de disco dos caches do Mixar e metadados da biblioteca no suporte do app.';

  @override
  String get settingsStorageOverviewTitle => 'Armazenamento do Mixar';

  @override
  String get settingsStorageMixarStorage => 'Armazenamento do Mixar';

  @override
  String settingsStorageUsed(String size) {
    return '$size usados';
  }

  @override
  String get settingsStorageStemCache => 'Cache de stems';

  @override
  String get settingsStorageStemModel => 'Modelo de stems';

  @override
  String get settingsStorageWaveform => 'Forma de onda';

  @override
  String get settingsStorageTrackMetadata => 'Metadados das faixas';

  @override
  String get settingsStorageSyncStemsTerm => 'Sincronizar stems';

  @override
  String get settingsStorageClearCacheTerm => 'Limpar cache';

  @override
  String get settingsStorageSyncStemTitle => 'Sincronizar cache de stems?';

  @override
  String get settingsStorageSyncStemBody =>
      'Remove arquivos de stem que não estão no banco da biblioteca e apaga linhas do banco cujos arquivos faltam. Arquivos de cache referenciados e o áudio original são mantidos.';

  @override
  String get settingsStorageSyncStemConfirm => 'Sincronizar cache de stems';

  @override
  String get settingsStorageSyncFailed => 'Falha na sincronização';

  @override
  String get settingsStorageClearFailed => 'Falha ao limpar';

  @override
  String get settingsStorageClearStemTitle => 'Limpar cache de stems?';

  @override
  String get settingsStorageClearStemBody =>
      'Apaga arquivos de stem gerados de todas as faixas. O áudio original da biblioteca não é alterado.';

  @override
  String get settingsStorageClearStemConfirm => 'Limpar cache de stems';

  @override
  String get settingsStorageClearStemOk => 'Cache de stems limpo';

  @override
  String get settingsStorageClearModelTitle =>
      'Limpar cache de modelos de stem?';

  @override
  String get settingsStorageClearModelBody =>
      'Apaga modelos de separação de stems baixados. Eles serão baixados de novo quando necessário.';

  @override
  String get settingsStorageClearModelConfirm =>
      'Limpar cache de modelos de stem';

  @override
  String get settingsStorageClearModelOk => 'Modelo de stems limpo';

  @override
  String get settingsStorageClearWaveformTitle =>
      'Limpar cache de formas de onda?';

  @override
  String get settingsStorageClearWaveformBody =>
      'Apaga overviews de forma de onda em cache. Eles são regenerados ao abrir uma faixa.';

  @override
  String get settingsStorageClearWaveformConfirm =>
      'Limpar cache de formas de onda';

  @override
  String get settingsStorageClearWaveformOk => 'Cache de formas de onda limpo';

  @override
  String get settingsControllersDescription =>
      'Mapeamentos MIDI e hardware conectado. Confie em um dispositivo para ativá-lo automaticamente ao conectar depois de Salvar.';

  @override
  String get settingsControllersMappingsTitle => 'Mapeamentos';

  @override
  String get settingsControllersMappingsDescription =>
      'Dispositivos confiáveis ligam-se quando os conecta.';

  @override
  String get settingsControllersUpdateAll => 'Atualizar todos';

  @override
  String get settingsControllersNoMappings =>
      'Ainda não há mapeamentos nos dados do app.';

  @override
  String get settingsControllersMidiPortsTitle => 'Portas MIDI';

  @override
  String get settingsControllersMidiPortsDescription =>
      'Entradas e saídas ligadas e o mapeamento usado por cada uma.';

  @override
  String get settingsControllersNoMidiPorts => 'Nenhuma porta MIDI detectada.';

  @override
  String get settingsControllersNoMapping => 'Sem mapeamento';

  @override
  String get settingsControllersDirectionIn => 'IN';

  @override
  String get settingsControllersDirectionOut => 'OUT';

  @override
  String get settingsControllersAttached => 'Anexado';

  @override
  String get settingsControllersUpdateAvailable => 'Atualização disponível';

  @override
  String get settingsControllersTrust => 'Confiar';

  @override
  String get settingsControllersAudio => 'Áudio';

  @override
  String settingsControllersAudioSemantics(String name) {
    return 'Sempre trocar o áudio para $name';
  }

  @override
  String get settingsControllersAttach => 'Anexar';

  @override
  String settingsControllersTrustSemantics(String name) {
    return 'Confiar no dispositivo $name';
  }

  @override
  String settingsControllersEnableSemantics(String name) {
    return 'Ativar $name';
  }

  @override
  String get mixxxImportTitle => 'Importar do Mixxx';

  @override
  String get mixxxImportDescription =>
      'Traga sua biblioteca Mixxx para o Mixar.';

  @override
  String mixxxImportFound(String path) {
    return 'Encontrado: $path';
  }

  @override
  String get mixxxImportCheckFailed =>
      'Não foi possível verificar uma biblioteca Mixxx.';

  @override
  String get mixxxImportLooking => 'Procurando uma biblioteca Mixxx…';

  @override
  String get mixxxImportNotFound =>
      'Nenhuma biblioteca Mixxx encontrada neste computador.';

  @override
  String get mixxxImportButton => 'Importar da biblioteca Mixxx…';

  @override
  String get mixxxImporting => 'Importando…';

  @override
  String get mixxxImportConfirmTitle => 'Importar do Mixxx?';

  @override
  String mixxxImportConfirmBody(
    String path,
    int trackCount,
    int missingFileCount,
    int playlistCount,
    int crateCount,
    int folderCount,
  ) {
    return 'Isso importa faixas, playlists, crates e pastas observadas de:\n$path\n\n$trackCount faixas ($missingFileCount ausentes), $playlistCount playlists, $crateCount crates, $folderCount pastas.\n\nArquivos ausentes são importados como faixas indisponíveis.';
  }

  @override
  String get mixxxImportReadFailed => 'Não foi possível ler a biblioteca Mixxx';

  @override
  String get mixxxImportFailed => 'Falha na importação do Mixxx';

  @override
  String mixxxImportFinishedWithErrors(int count) {
    return 'Importação do Mixxx terminou com $count erro(s)';
  }

  @override
  String get mixxxImportAlreadyImported => 'Biblioteca Mixxx já importada';

  @override
  String get mixxxImportNothing => 'Nada para importar do Mixxx';

  @override
  String mixxxImportUpdated(String updated, String missing) {
    return 'Atualizado do Mixxx: $updated$missing';
  }

  @override
  String mixxxImportImported(String parts, String missing) {
    return 'Importado $parts do Mixxx$missing';
  }

  @override
  String mixxxImportMissingSuffix(int count) {
    return ' ($count ausentes)';
  }

  @override
  String mixxxCountTracks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count faixas',
      one: '1 faixa',
    );
    return '$_temp0';
  }

  @override
  String mixxxCountPlaylists(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count playlists',
      one: '1 playlist',
    );
    return '$_temp0';
  }

  @override
  String mixxxCountCrates(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count crates',
      one: '1 crate',
    );
    return '$_temp0';
  }

  @override
  String mixxxCountFolders(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pastas',
      one: '1 pasta',
    );
    return '$_temp0';
  }

  @override
  String mixxxCountUpdated(int count) {
    return '$count atualizadas';
  }

  @override
  String get rekordboxImportTitle => 'Importar do Rekordbox';

  @override
  String get rekordboxImportDescription =>
      'Traga sua biblioteca Rekordbox para o Mixar.';

  @override
  String rekordboxImportFound(String path) {
    return 'Encontrado: $path';
  }

  @override
  String get rekordboxImportCheckFailed =>
      'Não foi possível verificar uma biblioteca Rekordbox.';

  @override
  String get rekordboxImportLooking => 'Procurando uma biblioteca Rekordbox…';

  @override
  String get rekordboxImportNotFound =>
      'Nenhuma biblioteca Rekordbox encontrada neste computador.';

  @override
  String get rekordboxImportButton => 'Importar da biblioteca Rekordbox…';

  @override
  String get rekordboxImporting => 'Importando…';

  @override
  String get rekordboxImportConfirmTitle => 'Importar do Rekordbox?';

  @override
  String rekordboxImportConfirmBody(
    String path,
    int trackCount,
    int missingFileCount,
    int playlistCount,
    int smartPlaylistCount,
    int folderCount,
    int hotCueCount,
    int loopCount,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      trackCount,
      locale: localeName,
      other: '$trackCount faixas',
      one: '1 faixa',
    );
    String _temp1 = intl.Intl.pluralLogic(
      missingFileCount,
      locale: localeName,
      other: '$missingFileCount ausentes',
      one: '1 ausente',
    );
    String _temp2 = intl.Intl.pluralLogic(
      playlistCount,
      locale: localeName,
      other: '$playlistCount playlists',
      one: '1 playlist',
    );
    String _temp3 = intl.Intl.pluralLogic(
      smartPlaylistCount,
      locale: localeName,
      other: '$smartPlaylistCount inteligentes',
      one: '1 inteligente',
    );
    String _temp4 = intl.Intl.pluralLogic(
      folderCount,
      locale: localeName,
      other: '$folderCount pastas',
      one: '1 pasta',
    );
    String _temp5 = intl.Intl.pluralLogic(
      hotCueCount,
      locale: localeName,
      other: '$hotCueCount hot cues',
      one: '1 hot cue',
    );
    String _temp6 = intl.Intl.pluralLogic(
      loopCount,
      locale: localeName,
      other: '$loopCount loops',
      one: '1 loop',
    );
    return 'Isso importa faixas, playlists, hot cues e loops de:\n$path\n\n$_temp0 ($_temp1), $_temp2 ($_temp3), $_temp4, $_temp5, $_temp6.\n\nArquivos ausentes são importados como faixas indisponíveis.';
  }

  @override
  String get rekordboxImportReadFailed =>
      'Não foi possível ler a biblioteca Rekordbox';

  @override
  String get rekordboxImportFailed => 'Falha na importação do Rekordbox';

  @override
  String rekordboxImportFinishedWithErrors(int count) {
    return 'Importação do Rekordbox terminou com $count erro(s)';
  }

  @override
  String get rekordboxImportAlreadyImported =>
      'Biblioteca Rekordbox já importada';

  @override
  String get rekordboxImportNothing => 'Nada para importar do Rekordbox';

  @override
  String rekordboxImportUpdated(String updated, String missing) {
    return 'Atualizado do Rekordbox: $updated$missing';
  }

  @override
  String rekordboxImportImported(String parts, String missing) {
    return 'Importado $parts do Rekordbox$missing';
  }

  @override
  String rekordboxImportMissingSuffix(int count) {
    return ' ($count ausentes)';
  }

  @override
  String rekordboxCountTracks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count faixas',
      one: '1 faixa',
    );
    return '$_temp0';
  }

  @override
  String rekordboxCountPlaylists(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count playlists',
      one: '1 playlist',
    );
    return '$_temp0';
  }

  @override
  String rekordboxCountHotCues(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hot cues',
      one: '1 hot cue',
    );
    return '$_temp0';
  }

  @override
  String rekordboxCountLoops(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count loops',
      one: '1 loop',
    );
    return '$_temp0';
  }

  @override
  String rekordboxCountUpdated(int count) {
    return '$count atualizadas';
  }

  @override
  String get cdjExportTitle => 'Exportar para CDJ USB';

  @override
  String get cdjExportDescription =>
      'Grava playlists e coleções de pastas em um pendrive para CDJ/XDJ Pioneer, para os players navegarem sem o Rekordbox. Cada exportação é somada ao que o pendrive já tem.';

  @override
  String get cdjExportDestination => 'Destino';

  @override
  String get cdjExportDestinationHint => 'Pendrive ou pasta';

  @override
  String get cdjExportDestinationMissing =>
      'Escolha um destino (pendrive ou pasta).';

  @override
  String get cdjExportBrowse => 'Procurar…';

  @override
  String get cdjExportCollection => 'Coleção';

  @override
  String get cdjExportOverride => 'Sobrescrever arquivos já no pendrive';

  @override
  String get cdjExportConfirmAction => 'Exportar';

  @override
  String get cdjExporting => 'Exportando…';

  @override
  String get cdjExportFailed => 'Falha na exportação para CDJ USB';

  @override
  String get cdjExportDoneTitle => 'Exportado';

  @override
  String cdjExportDoneWithWarnings(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Exportado com $count avisos',
      one: 'Exportado com 1 aviso',
    );
    return '$_temp0';
  }

  @override
  String cdjExportDoneWithErrors(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Exportado com $count erros',
      one: 'Exportado com 1 erro',
    );
    return '$_temp0';
  }

  @override
  String get cdjExportDoneAction => 'Concluído';

  @override
  String get cdjExportTryAgain => 'Tentar novamente';

  @override
  String get cdjExportClose => 'Fechar';

  @override
  String get cdjExportUsbDrive => 'Pendrive USB';

  @override
  String cdjExportExported(String parts) {
    return 'Exportado $parts';
  }

  @override
  String get cdjExportNothing => 'Nada para exportar';

  @override
  String cdjCountTracks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count faixas',
      one: '1 faixa',
    );
    return '$_temp0';
  }

  @override
  String cdjCountReused(int count) {
    return '$count reaproveitadas';
  }

  @override
  String cdjCountPlaylists(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count playlists',
      one: '1 playlist',
    );
    return '$_temp0';
  }

  @override
  String cdjCountFolders(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pastas',
      one: '1 pasta',
    );
    return '$_temp0';
  }

  @override
  String cdjCountCopied(String size) {
    return '$size copiados';
  }

  @override
  String get settingsStorageStemAlreadyInSync =>
      'Cache de stems já sincronizado';

  @override
  String settingsStorageRemovedOrphans(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Removidos $count arquivos de stem órfãos',
      one: 'Removido 1 arquivo de stem órfão',
    );
    return '$_temp0';
  }

  @override
  String get settingsAnalyticsTitle => 'Análises';

  @override
  String get settingsAnalyticsSubtitle =>
      'Partilhe inicializações do app e relatórios de erro.';

  @override
  String get settingsAnalyticsToggle =>
      'Enviar inicializações do app e relatórios de erro';

  @override
  String get settingsLibraryVisibleFields => 'Campos visíveis';

  @override
  String get settingsLibraryFieldAlbum => 'Álbum';

  @override
  String get settingsLibraryFieldGenre => 'Género';

  @override
  String get settingsLibraryFieldYear => 'Ano';

  @override
  String get settingsLibraryFieldTrackNumber => 'Número da faixa';

  @override
  String get settingsLibraryFieldDiscNumber => 'Número do disco';

  @override
  String get settingsLibraryFieldComment => 'Comentário';

  @override
  String get settingsLibraryFieldIsrc => 'ISRC';

  @override
  String get settingsLibraryFieldDuration => 'Duração';

  @override
  String get settingsLibraryFieldRating => 'Avaliação';

  @override
  String get settingsLibraryFieldColor => 'Etiqueta de cor';

  @override
  String get settingsLibraryFieldBpm => 'BPM';

  @override
  String get settingsLibraryFieldKey => 'Tom';

  @override
  String get onboardingLibraryNotFound =>
      'Nenhuma outra biblioteca de software de mixagem foi encontrada neste computador. Pode verificar isto nas Configurações.';

  @override
  String get settingsSectionCurves => 'Curvas';

  @override
  String get settingsCurvesDescription =>
      'Crie curvas e conjuntos de curvas personalizados para o crossfader e importe ou exporte pelo adaptador do VirtualDJ.';

  @override
  String get curvesCustomTitle => 'Curvas personalizadas';

  @override
  String get curvesCustomDescription =>
      'Uma curva mapeia a posição do fader para o ganho. Curvas A/B editam os decks A e B separadamente; curvas escalares controlam um único valor.';

  @override
  String get curvesSetsTitle => 'Conjuntos de curvas';

  @override
  String get curvesSetsDescription =>
      'Um conjunto percorre duas ou mais curvas A/B conforme o botão de morph se move.';

  @override
  String get curvesImportExportTitle => 'Importar e exportar';

  @override
  String get curvesImportExportDescription =>
      'Mova curvas personalizadas do crossfader de e para o VirtualDJ pelo adaptador de configurações.';

  @override
  String get curvesExportCurveLabel => 'Curva';

  @override
  String get curvesNew => 'Nova curva';

  @override
  String get curvesNewSet => 'Novo conjunto';

  @override
  String get curvesEmpty => 'Ainda não há curvas personalizadas.';

  @override
  String get curvesEmptySets => 'Ainda não há conjuntos de curvas.';

  @override
  String get curvesScalar => 'Escalar';

  @override
  String get curvesAb => 'A/B';

  @override
  String get curvesChannelA => 'Deck A';

  @override
  String get curvesChannelB => 'Deck B';

  @override
  String get curvesScalarCurve => 'Curva escalar';

  @override
  String get curvesSelectToEdit => 'Selecione uma curva para editar.';

  @override
  String get curvesSelectSetToEdit =>
      'Selecione um conjunto de curvas para editar.';

  @override
  String get curvesRename => 'Renomear';

  @override
  String get curvesDelete => 'Eliminar';

  @override
  String get curvesAddPoint => 'Adicionar ponto';

  @override
  String get curvesRemovePoint => 'Remover ponto';

  @override
  String get curvesPointX => 'Ponto X';

  @override
  String get curvesPointY => 'Ponto Y';

  @override
  String get curvesChartHint =>
      'Arraste um ponto para movê-lo. Toque no gráfico para adicionar um ponto.';

  @override
  String curvesChartSemantics(String name) {
    return 'Gráfico da curva $name';
  }

  @override
  String curvesMorphSemantics(String name) {
    return 'Pré-visualização do morph de $name';
  }

  @override
  String curvesSegment(int index) {
    return 'Interpolação do segmento $index';
  }

  @override
  String get curvesSegmentLinear => 'Linear';

  @override
  String get curvesSegmentExponential => 'Exponencial';

  @override
  String get curvesSegmentLogarithmic => 'Logarítmica';

  @override
  String get curvesSegmentCubicBezier => 'Bézier cúbica';

  @override
  String get curvesRate => 'Taxa';

  @override
  String get curvesBezierC1X => 'Ponto 1 X';

  @override
  String get curvesBezierC1Y => 'Ponto 1 Y';

  @override
  String get curvesBezierC2X => 'Ponto 2 X';

  @override
  String get curvesBezierC2Y => 'Ponto 2 Y';

  @override
  String get curvesMembers => 'Membros';

  @override
  String get curvesAddMember => 'Adicionar membro';

  @override
  String get curvesMoveUp => 'Mover para cima';

  @override
  String get curvesMoveDown => 'Mover para baixo';

  @override
  String get curvesSetHint =>
      'O botão de morph mistura membros adjacentes em ordem; o primeiro membro é 0 e o último é 1.';

  @override
  String get curvesMorphPreview => 'Pré-visualização do morph';

  @override
  String curvesMemberCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count membros',
      one: '1 membro',
    );
    return '$_temp0';
  }

  @override
  String get curvesCreateTitle => 'Nova curva';

  @override
  String get curvesCreateSetTitle => 'Novo conjunto de curvas';

  @override
  String get curvesRenameTitle => 'Renomear curva';

  @override
  String get curvesRenameSetTitle => 'Renomear conjunto de curvas';

  @override
  String get curvesName => 'Nome';

  @override
  String get curvesId => 'Id';

  @override
  String get curvesIdHint =>
      'Usado por mapeamentos de controlador e configurações. Letras minúsculas, dígitos e sublinhados.';

  @override
  String get curvesControl => 'Controlo';

  @override
  String get curvesControlAb => 'A/B (crossfader)';

  @override
  String get curvesControlScalar => 'Escalar (canal, tempo, FX)';

  @override
  String get curvesCancel => 'Cancelar';

  @override
  String get curvesCreateCurve => 'Criar curva';

  @override
  String get curvesCreateSet => 'Criar conjunto';

  @override
  String get curvesSave => 'Guardar';

  @override
  String get curvesImport => 'Importar do VirtualDJ';

  @override
  String get curvesImportCurve => 'Importar curva';

  @override
  String get curvesImporting => 'A importar…';

  @override
  String get curvesExport => 'Exportar para VirtualDJ';

  @override
  String get curvesExporting => 'A exportar…';

  @override
  String get curvesImportTitle => 'Importar curva do VirtualDJ';

  @override
  String get curvesImportHelp =>
      'Cole as duas opções do crossfader do VirtualDJ. Um script de pontos personalizado torna-se uma curva A/B nativa editável.';

  @override
  String get curvesImportCurveLabel => 'crossfaderCurve';

  @override
  String get curvesImportCurveHint =>
      'Nome de preset ou quantidade, ex.: Smooth, Cut, 30%';

  @override
  String get curvesImportCustomLabel => 'crossfaderCustom';

  @override
  String get curvesImportCustomHint => '0=[1,0]/0.5=[0.5,0.5]/1=[0,1]';

  @override
  String get curvesExportTitle => 'Curva do VirtualDJ';

  @override
  String get curvesExportCustomLabel => 'crossfaderCustom';

  @override
  String get curvesCopy => 'Copiar';

  @override
  String get curvesCopied => 'Copiado';

  @override
  String get curvesClose => 'Fechar';

  @override
  String curvesImported(String name) {
    return '“$name” importada';
  }

  @override
  String get curvesInUseTitle => 'A curva está em uso';

  @override
  String curvesInUseBody(String name) {
    return 'Remova “$name” primeiro dos conjuntos de curvas que a referenciam.';
  }

  @override
  String get curvesDefaultInUseTitle => 'A curva é a predefinida';

  @override
  String curvesDefaultInUseBody(String name) {
    return 'Escolha outra curva predefinida do crossfader antes de eliminar “$name”.';
  }

  @override
  String get curvesDeleteConfirmTitle => 'Eliminar curva?';

  @override
  String get curvesDeleteSetConfirmTitle => 'Eliminar conjunto de curvas?';

  @override
  String get curvesDeleteStays => 'Suas outras curvas';

  @override
  String get curvesDeleteSetStays => 'As curvas do conjunto';

  @override
  String get curvesDeleteCurve => 'Eliminar curva';

  @override
  String get curvesDeleteSet => 'Eliminar conjunto';

  @override
  String get settingsShowTooltipsDescription =>
      'Ajuda curta ao passar o cursor sobre um controlo.';

  @override
  String get settingsLayoutLibraryDocked => 'Fixa';

  @override
  String get settingsLayoutLibraryInDrawer => 'Numa gaveta';

  @override
  String get settingsAudioChannels => 'Canais';

  @override
  String get settingsControllersRestoreShipped => 'Restaurar versão incluída';

  @override
  String settingsControllersVersion(String version) {
    return 'Versão $version';
  }

  @override
  String settingsControllersVersionStatus(String version, String status) {
    return 'Versão $version · $status';
  }

  @override
  String settingsControllersMappingId(String id) {
    return 'ID do mapeamento: $id';
  }

  @override
  String settingsControllersDeviceId(String id) {
    return 'ID do dispositivo: $id';
  }

  @override
  String get settingsControllersMoreActions => 'Mais ações';

  @override
  String get settingsAudioChannelLeft => 'Esquerda';

  @override
  String get settingsAudioChannelRight => 'Direita';
}

/// The translations for Portuguese, as used in Brazil (`pt_BR`).
class AppLocalizationsPtBr extends AppLocalizationsPt {
  AppLocalizationsPtBr() : super('pt_BR');

  @override
  String get settingsPrivacyDescription =>
      'Inicializações do app e relatórios de erro.';

  @override
  String get settingsLayoutPresetDescription =>
      'Define as opções abaixo. Você ainda pode alterar cada uma.';

  @override
  String get settingsLayoutPresetMobile => 'Celular';

  @override
  String get settingsLayoutMixerMetersNoneSubtitle =>
      'Sem medidores nos decks; as colunas de canal dispensam a faixa do medidor.';

  @override
  String get settingsLayoutMixerMetersMonoSubtitle =>
      'Uma escada por deck (máximo de esquerda/direita).';

  @override
  String get settingsLayoutFxBarDescription =>
      'Exibido na barra superior. Os níveis sempre ficam lá.';

  @override
  String get settingsLayoutDeckCountDescription =>
      'Alterar isso reinicia o mecanismo de áudio.';

  @override
  String get settingsLayoutLibraryDrawerDescription =>
      'Acoplada abaixo dos decks ou em uma gaveta por cima.';

  @override
  String get settingsUiOnboardingDescription =>
      'Mostrar os passos de boas-vindas na próxima vez que o Mixar abrir.';

  @override
  String get onboardingLanguage => 'Idioma';

  @override
  String get onboardingLanguageSystem => 'Idioma do sistema';

  @override
  String get onboardingAppearanceBody =>
      'Escolha um tema e uma cor de destaque. O app inteiro muda conforme você escolhe.';

  @override
  String get onboardingThemeSystem => 'Sistema';

  @override
  String get onboardingThemeSystemSubtitle => 'Segue o seu computador';

  @override
  String get onboardingThemeLight => 'Claro';

  @override
  String get onboardingThemeLightSubtitle => 'Para ambientes claros';

  @override
  String get onboardingThemeDark => 'Escuro';

  @override
  String get onboardingThemeDarkSubtitle => 'Para cabines escuras';

  @override
  String get onboardingLibraryTitleFound => 'Traga a sua biblioteca';

  @override
  String get onboardingLibraryBody =>
      'Escolha uma pasta de faixas. Seus arquivos nunca são movidos.';

  @override
  String get onboardingLibraryBodyFound =>
      'O Mixar encontrou música de outros apps de DJ. Importe para manter suas playlists. Nenhum arquivo é movido.';

  @override
  String get onboardingLibraryChooseFolder => 'Escolher uma pasta de música';

  @override
  String get onboardingLibraryImportSubtitle =>
      'Encontrada neste computador. Clique para importar.';

  @override
  String get onboardingLibraryFolderAlternative =>
      'Sua música está em outro lugar?';

  @override
  String get onboardingLibraryAddingFolder => 'Adicionando pasta…';

  @override
  String get onboardingPrivacyTitle => 'Seus dados, sua escolha';

  @override
  String get onboardingPrivacyBody =>
      'Compartilhar ajuda a encontrar problemas e melhorar o Mixar. Envia inicializações do app e relatórios de erro. Seus arquivos de música nunca são enviados.';

  @override
  String get onboardingPrivacyShareNothingTitle => 'Não compartilhar nada';

  @override
  String get onboardingPrivacyShareNothingSubtitle =>
      'Nenhum dado de uso ou relatório de erro é enviado.';

  @override
  String get onboardingPrivacyShareAnonymousTitle =>
      'Compartilhar dados do aplicativo';

  @override
  String get onboardingPrivacyShareAnonymousSubtitle =>
      'Inicializações do app e relatórios de erro.';

  @override
  String get onboardingPrivacyFootnote =>
      'Seus arquivos de música nunca são enviados, e caminhos absolutos de arquivos são removidos dos relatórios de erro. Você pode mudar isso em Configurações.';

  @override
  String get onboardingControllersMappings =>
      'Os mapeamentos dos botões ficam em Configurações, em Controladores.';

  @override
  String get onboardingControllersTrustedSubtitle =>
      'De confiança. Conecta sozinho.';

  @override
  String get onboardingControllersUntrustedSubtitle => 'Clique para confiar.';

  @override
  String get onboardingLibraryFolderHint =>
      'O Mixar lê os arquivos onde eles estão.';

  @override
  String get libraryAudioAccessDenied =>
      'O Mixar precisa de acesso aos seus arquivos de áudio para ler uma pasta. Permita o acesso à música para o Mixar nas configurações do sistema e tente novamente.';

  @override
  String libraryFolderImportEmpty(String name) {
    return 'Nenhum arquivo de áudio encontrado em “$name”.';
  }

  @override
  String libraryFolderImportUnreadable(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Não foi possível ler $count arquivos em “$name”.',
      one: 'Não foi possível ler 1 arquivo em “$name”.',
    );
    return '$_temp0';
  }

  @override
  String get onboardingReadyTitle => 'Está tudo pronto';

  @override
  String get onboardingReadyBody =>
      'Três coisas para saber antes da sua primeira mixagem.';

  @override
  String get onboardingTipLoadTitle => 'Carregue uma faixa';

  @override
  String get onboardingTipLoadBody =>
      'Arraste-a para um deck ou dê um duplo clique nela.';

  @override
  String get onboardingTipAnalyzeBody =>
      'Batida, tonalidade e BPM são detectados para você.';

  @override
  String get onboardingTipSettingsBody =>
      'Tudo o que você escolheu aqui também está em Configurações.';

  @override
  String onboardingControllersDetected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count controladores encontrados. Confie nos que devem se conectar sozinhos da próxima vez.',
      one: 'Um controlador encontrado. Confie nele e ele se conecta sozinho da próxima vez.',
    );
    return '$_temp0';
  }

  @override
  String get settingsDeckVinylBrakePause => 'Freio de vinil no pause';

  @override
  String get settingsDeckVinylBrakePauseHint =>
      'Pause desacelera o deck como toca-discos, em vez de cortar na hora.';

  @override
  String get settingsDeckVinylBrakePauseToggle => 'Frear no pause';

  @override
  String get settingsDeckVinylBrakeStopTime => 'Tempo de parada';

  @override
  String get settingsDeckVinylBrakeStopTimeHint =>
      'Quanto tempo o prato leva para parar após o pause.';

  @override
  String get settingsDeckEndWarning => 'Aviso de faixa acabando';

  @override
  String get settingsDeckEndWarningHint =>
      'Faz a waveform e os detalhes da faixa piscarem quando uma faixa tocando está perto do fim.';

  @override
  String get settingsDeckEndWarningWindow => 'Avisar antes do fim';

  @override
  String get settingsDeckEndWarningToggle => 'Piscar antes do fim da faixa';

  @override
  String get settingsDeckFaderStart => 'Início pelo fader';

  @override
  String get settingsDeckFaderStartHint =>
      'Inicia ou para a reprodução ao mover o fader do canal para longe ou de volta ao fundo.';

  @override
  String get settingsDeckFaderStartToggle => 'Ativar início pelo fader';

  @override
  String get settingsDeckFaderStartThreshold => 'Limiar do fader';

  @override
  String get settingsDeckFaderStartThresholdHint =>
      'Quão alto o fader precisa subir antes de contar como aberto.';

  @override
  String settingsDeckFaderStartThresholdPercent(int percent) {
    return '$percent %';
  }

  @override
  String get settingsDeckFaderStartOnNonZero => 'Quando o fader abre';

  @override
  String get settingsDeckFaderStartOnZero => 'Quando o fader fecha';

  @override
  String get settingsDeckFaderStartOnNonZeroPlay => 'Tocar';

  @override
  String get settingsDeckFaderStartOnNonZeroTogglePlay => 'Alternar reprodução';

  @override
  String get settingsDeckFaderStartOnNonZeroNothing => 'Nada';

  @override
  String get settingsDeckFaderStartOnZeroPause => 'Pausar';

  @override
  String get settingsDeckFaderStartOnZeroPauseAndCue =>
      'Pausar e voltar ao cue';

  @override
  String get settingsDeckFaderStartOnZeroNothing => 'Nada';

  @override
  String settingsStepperDecrease(String field) {
    return 'Diminuir $field';
  }

  @override
  String settingsStepperIncrease(String field) {
    return 'Aumentar $field';
  }

  @override
  String get settingsLibraryStemsDescription =>
      'Modelo e codec usados ao gravar caches de stems separados.';

  @override
  String get settingsLibraryStemModel => 'Modelo de stems';

  @override
  String get settingsControllersMappingsDescription =>
      'Dispositivos confiáveis se conectam quando você os conecta.';

  @override
  String get settingsControllersMidiPortsDescription =>
      'Entradas e saídas conectadas e o mapeamento usado por cada uma.';

  @override
  String get settingsAnalyticsTitle => 'Análises';

  @override
  String get settingsAnalyticsSubtitle =>
      'Compartilhe inicializações do app e relatórios de erro.';

  @override
  String get settingsAnalyticsToggle =>
      'Enviar inicializações do app e relatórios de erro';

  @override
  String get onboardingLibraryNotFound =>
      'Nenhuma outra biblioteca de software de mixagem foi encontrada neste computador. Você pode verificar isso em Configurações.';

  @override
  String get settingsShowTooltipsDescription =>
      'Ajuda curta ao passar o mouse sobre um controle.';

  @override
  String get settingsLayoutLibraryDocked => 'Acoplada';

  @override
  String get settingsLayoutLibraryInDrawer => 'Em uma gaveta';
}
