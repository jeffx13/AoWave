#include "system/sounds.h"
#include "app/logger.h"
#include "app/settings.h"
#include "system/platform.h"
#include <QFile>
#include <QHash>
#include <QtEndian>
#include <algorithm>
#include <vector>
#include <wrl/client.h>
#include <xaudio2.h>

namespace {

struct Wave {
    WAVEFORMATEX format{};
    QByteArray file, samples;
};

Wave read(const QString &name) {
    Wave wave;
    QFile file(QStringLiteral(":/" MAIN_MODULE_URI "/resources/sounds/%1.wav").arg(name));
    if (!file.open(QIODevice::ReadOnly)) return wave;
    wave.file = file.readAll();
    for (qsizetype at = 12; at + 8 <= wave.file.size();) {
        const QByteArrayView id = QByteArrayView(wave.file).sliced(at, 4);
        const qsizetype size = std::min<qsizetype>(qFromLittleEndian<quint32>(wave.file.constData() + at + 4), wave.file.size() - at - 8);
        const char *body = wave.file.constData() + at + 8;
        if (id == "fmt " && size >= 16) memcpy(&wave.format, body, 16);
        if (id == "data") wave.samples = QByteArray::fromRawData(body, size);
        at += 8 + size + (size & 1);
    }
    return wave;
}

constexpr int kVoices = 12;
constexpr int kRestMs = 4000;

}

struct Sounds::Mixer {
    struct Voice { IXAudio2SourceVoice *voice; WAVEFORMATEX format; };
    Microsoft::WRL::ComPtr<IXAudio2> audio;
    std::vector<Voice> voices;
    QHash<QString, Wave> waves;
    bool running = false;

    bool open() {
        if (!audio) {
            IXAudio2MasteringVoice *master = nullptr;
            if (FAILED(XAudio2Create(&audio)) || FAILED(audio->CreateMasteringVoice(&master))) {
                logWarn() << "Sounds" << "no output for them";
                audio.Reset();
                return false;
            }
            running = true;
        }
        if (!running) running = SUCCEEDED(audio->StartEngine());
        return running;
    }

    bool silent() const {
        return std::ranges::none_of(voices, [](const Voice &one) {
            XAUDIO2_VOICE_STATE state;
            one.voice->GetState(&state, XAUDIO2_VOICE_NOSAMPLESPLAYED);
            return state.BuffersQueued > 0;
        });
    }

    IXAudio2SourceVoice *free(const WAVEFORMATEX &format) {
        for (const Voice &one : voices) {
            XAUDIO2_VOICE_STATE state;
            one.voice->GetState(&state, XAUDIO2_VOICE_NOSAMPLESPLAYED);
            if (state.BuffersQueued == 0 && one.format.nChannels == format.nChannels && one.format.nSamplesPerSec == format.nSamplesPerSec
                && one.format.wBitsPerSample == format.wBitsPerSample)
                return one.voice;
        }
        IXAudio2SourceVoice *voice = nullptr;
        if (voices.size() >= kVoices || FAILED(audio->CreateSourceVoice(&voice, &format, 0, 4))) return nullptr;
        voices.push_back({voice, format});
        return voice;
    }

    ~Mixer() {
        for (const Voice &one : voices) one.voice->DestroyVoice();
        if (audio) audio->StopEngine();
    }
};

Sounds::Sounds(QObject *parent) : QObject(parent), m_mixer(std::make_unique<Mixer>()) {
    // an engine that runs keeps the PC from going to sleep
    m_rest.setInterval(kRestMs);
    connect(&m_rest, &QTimer::timeout, this, [this] {
        if (!m_mixer->silent()) return;
        m_rest.stop();
        m_mixer->audio->StopEngine();
        m_mixer->running = false;
    });
}

Sounds::~Sounds() = default;

void Sounds::play(const QString &name, double pitch, double gain) {
    const Settings &settings = Settings::instance();
    if (m_hushed || Platform::quiet() || !settings.get(Config::Sounds)) return;
    auto wave = m_mixer->waves.constFind(name);
    if (wave == m_mixer->waves.cend()) wave = m_mixer->waves.insert(name, read(name));
    if (wave->samples.isEmpty() || !m_mixer->open()) return;
    IXAudio2SourceVoice *voice = m_mixer->free(wave->format);
    if (!voice) return;
    const double loud = settings.get(Config::SoundVolume) / 100.0;
    voice->SetFrequencyRatio(float(std::clamp(pitch, 0.25, 4.0)));
    // the ear hears a square as even steps
    voice->SetVolume(float(std::clamp(gain, 0.0, 1.0) * loud * loud));
    XAUDIO2_BUFFER buffer{};
    buffer.Flags = XAUDIO2_END_OF_STREAM;
    buffer.AudioBytes = UINT32(wave->samples.size());
    buffer.pAudioData = reinterpret_cast<const BYTE *>(wave->samples.constData());
    if (SUCCEEDED(voice->SubmitSourceBuffer(&buffer))) voice->Start();
    m_rest.start();
}
