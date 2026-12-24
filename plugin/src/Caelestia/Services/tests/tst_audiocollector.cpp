#include <qobject.h>
#include <qtest.h>

#include <pipewire/pipewire.h>

#include <semaphore>

#include "../audiocollector.hpp"

// Stands in for a stalled stream: it reaches STREAMING, which disarms the worker's timer, then never calls back.
// These definitions override the libpipewire ones, while the loop under test stays real.
struct pw_stream {
    const pw_stream_events* events;
    void* data;
};

namespace {

std::binary_semaphore g_streaming{ 0 };

} // namespace

extern "C" {

pw_stream* pw_stream_new_simple(
    pw_loop* /*loop*/, const char* /*name*/, pw_properties* props, const pw_stream_events* events, void* data) {
    pw_properties_free(props);
    return new pw_stream{ .events = events, .data = data };
}

// NOLINTNEXTLINE(misc-const-correctness) -- C signature must match libpipewire
int pw_stream_connect(pw_stream* stream, pw_direction /*direction*/, uint32_t /*target_id*/, pw_stream_flags /*flags*/,
    const spa_pod** /*params*/, uint32_t /*n_params*/) {
    stream->events->state_changed(stream->data, PW_STREAM_STATE_PAUSED, PW_STREAM_STATE_STREAMING, nullptr);
    g_streaming.release();
    return 0;
}

// NOLINTNEXTLINE(misc-const-correctness) -- C signature must match libpipewire
void pw_stream_destroy(pw_stream* stream) {
    delete stream;
}
}

using caelestia::shell::services::AudioCollector;

namespace {

// A regression here deadlocks in unref(), which CTest reports as a timeout.
class TestAudioCollector : public QObject {
    Q_OBJECT

private slots:
    static void stopsWhileStreamIsStalled();
    static void stopsDuringStartup();
};

void TestAudioCollector::stopsWhileStreamIsStalled() {
    QObject ref;
    AudioCollector::instance().ref(&ref);
    g_streaming.acquire();
    QTest::qWait(50); // Let the worker block in its loop

    AudioCollector::instance().unref(&ref);
}

void TestAudioCollector::stopsDuringStartup() {
    for (int i = 0; i < 200; ++i) {
        QObject ref;
        AudioCollector::instance().ref(&ref);
        QTest::qSleep(i % 4); // Vary where in the worker's setup the stop lands
        AudioCollector::instance().unref(&ref);
        g_streaming.acquire();
    }
}

} // namespace

QTEST_GUILESS_MAIN(TestAudioCollector)

#include "tst_audiocollector.moc"
