/**
 * This implements logging to a file and cout.
 *
 * (c) 2002 Jörg M. Winterstein
 * (c) 2017 Stefan Schmidt
 **/

#include "Logdatei.hpp"
#include <iostream>
#include <filesystem>
#include <cstdlib>
namespace fs = std::filesystem;

/**
 * Construct the Logger object and open the logfile
 **/
Logdatei::Logdatei(const std::string &filename)
    : filename_(filename), file(std::ofstream(filename)), delLogFile(false) {
    // Reduce unnecessary syncs
    std::cout.sync_with_stdio(false);

    if (!file) {
        std::cerr << "Unable to open logfile (" << filename << ")!" << std::endl;
#if !defined(__APPLE__)
        exit(EXIT_FAILURE);
#endif
    }
}

Logdatei::~Logdatei() {
    // make sure no output gets lost
    flush();
    if (file.is_open()) {
        file.close();
        // Kein Fehler im Game? Dann Logfile löschen
        if (delLogFile)
            fs::remove(fs::path(filename_));
    }
}

/**
 * Puts the internal buffer into the output-streams, flushes them and empties the buffer
 **/
void Logdatei::flush() {
    // print to both outputs
    std::cout << this->str();
    std::cout << std::flush;
    if (this->file.is_open()) {
        this->file << this->str();
        this->file << std::flush;
    }

    // empty internal buffer
    this->str("");
}
