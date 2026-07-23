#include "BenPort.h"

#include "2s2h/resource/type/Scene.h"
#include "2s2h/resource/type/TextMM.h"

#include <cstdint>
#include <cstring>
#include <fstream>
#include <iterator>
#include <stdexcept>
#include <string>
#include <vector>

extern "C" MessageTableEntry* sMessageTableNES;
extern "C" MessageTableEntry* sMessageTableCredits;

MessageTableEntry* OTRMessage_LoadTable(const char* filePath, bool isNES) {
    auto file = std::static_pointer_cast<SOH::TextMM>(
        Ship::Context::GetRawInstance()->GetResourceManager()->LoadResource(filePath));

    if (file == nullptr) {
        return nullptr;
    }

    MessageTableEntry* table =
        (MessageTableEntry*)malloc(sizeof(MessageTableEntry) * (file->messages.size() + 1));

    for (size_t i = 0; i < file->messages.size(); i++) {
        table[i].textId = file->messages[i].id;
        table[i].typePos =
            (file->messages[i].textboxType << 4) | file->messages[i].textboxYPos;
        table[i].segment = (const char*)malloc(file->messages[i].msg.size() + 11);

        auto segment = (char*)table[i].segment;
        segment[0] = file->messages[i].textboxType;
        segment[1] = file->messages[i].textboxYPos;
        segment[2] = file->messages[i].icon;
        segment[3] = (file->messages[i].nextMessageID & 0xFF00) >> 8;
        segment[4] = (file->messages[i].nextMessageID & 0x00FF);
        segment[5] = (file->messages[i].firstItemCost & 0xFF00) >> 8;
        segment[6] = (file->messages[i].firstItemCost & 0x00FF);
        segment[7] = (file->messages[i].secondItemCost & 0xFF00) >> 8;
        segment[8] = (file->messages[i].secondItemCost & 0x00FF);
        segment[9] = 0xFF;
        segment[10] = 0xFF;

        memcpy((void*)(&table[i].segment[11]),
               file->messages[i].msg.c_str(),
               file->messages[i].msg.size());

        table[i].msgSize = file->messages[i].msg.size() + 11;
    }

    return table;
}

namespace {

uint16_t ReadLE16(const std::vector<uint8_t>& data, size_t& pos) {
    if (pos + 2 > data.size()) {
        throw std::runtime_error("Unexpected end of German message resource");
    }

    const uint16_t value = static_cast<uint16_t>(data[pos]) |
                           (static_cast<uint16_t>(data[pos + 1]) << 8);
    pos += 2;
    return value;
}

uint32_t ReadLE32(const std::vector<uint8_t>& data, size_t& pos) {
    if (pos + 4 > data.size()) {
        throw std::runtime_error("Unexpected end of German message resource");
    }

    const uint32_t value = static_cast<uint32_t>(data[pos]) |
                           (static_cast<uint32_t>(data[pos + 1]) << 8) |
                           (static_cast<uint32_t>(data[pos + 2]) << 16) |
                           (static_cast<uint32_t>(data[pos + 3]) << 24);
    pos += 4;
    return value;
}

MessageTableEntry* OTRMessage_LoadExternalTable(const std::string& filePath) {
    std::ifstream stream(filePath, std::ios::binary);

    if (!stream) {
        return nullptr;
    }

    std::vector<uint8_t> data(
        (std::istreambuf_iterator<char>(stream)),
        std::istreambuf_iterator<char>());

    if (data.size() < 0x44 ||
        data[4] != 'M' ||
        data[5] != 'X' ||
        data[6] != 'T' ||
        data[7] != 'O') {
        return nullptr;
    }

    size_t pos = 0x40;
    const uint32_t messageCount = ReadLE32(data, pos);

    auto* table = static_cast<MessageTableEntry*>(
        malloc(sizeof(MessageTableEntry) * (messageCount + 1)));

    if (table == nullptr) {
        return nullptr;
    }

    try {
        for (uint32_t i = 0; i < messageCount; ++i) {
            const uint16_t textId = ReadLE16(data, pos);
            const uint8_t textboxType = data.at(pos++);
            const uint8_t textboxYPos = data.at(pos++);
            const uint16_t icon = ReadLE16(data, pos);
            const uint16_t nextMessageId = ReadLE16(data, pos);
            const uint16_t firstItemCost = ReadLE16(data, pos);
            const uint16_t secondItemCost = ReadLE16(data, pos);
            const uint32_t messageSize = ReadLE32(data, pos);

            if (pos + messageSize > data.size()) {
                throw std::runtime_error("Invalid German message size");
            }

            table[i].textId = textId;
            table[i].typePos = (textboxType << 4) | textboxYPos;
            table[i].segment = static_cast<const char*>(malloc(messageSize + 11));

            auto* segment = const_cast<char*>(table[i].segment);

            if (segment == nullptr) {
                throw std::runtime_error("Could not allocate German message");
            }

            segment[0] = static_cast<char>(textboxType);
            segment[1] = static_cast<char>(textboxYPos);
            segment[2] = static_cast<char>(icon & 0xFF);
            segment[3] = static_cast<char>((nextMessageId >> 8) & 0xFF);
            segment[4] = static_cast<char>(nextMessageId & 0xFF);
            segment[5] = static_cast<char>((firstItemCost >> 8) & 0xFF);
            segment[6] = static_cast<char>(firstItemCost & 0xFF);
            segment[7] = static_cast<char>((secondItemCost >> 8) & 0xFF);
            segment[8] = static_cast<char>(secondItemCost & 0xFF);
            segment[9] = static_cast<char>(0xFF);
            segment[10] = static_cast<char>(0xFF);

            memcpy(segment + 11, data.data() + pos, messageSize);

            table[i].msgSize = messageSize + 11;
            pos += messageSize;
        }
    } catch (...) {
        free(table);
        return nullptr;
    }

    return table;
}

} // namespace

extern "C" void OTRMessage_Init() {
    sMessageTableNES = OTRMessage_LoadExternalTable("message_data_static_de.bin");

    if (sMessageTableNES == nullptr) {
        sMessageTableNES =
            OTRMessage_LoadTable("text/message_data_static/message_data_static", true);
    }

    auto file2 = std::static_pointer_cast<SOH::TextMM>(
        Ship::Context::GetRawInstance()->GetResourceManager()->LoadResource(
            "text/staff_message_data_static/staff_message_data_static"));

    sMessageTableCredits =
        (MessageTableEntry*)malloc(sizeof(MessageTableEntry) * file2->messages.size());

    for (size_t i = 0; i < file2->messages.size(); i++) {
        sMessageTableCredits[i].textId = file2->messages[i].id;
        sMessageTableCredits[i].typePos =
            (file2->messages[i].textboxType << 4) | file2->messages[i].textboxYPos;
        sMessageTableCredits[i].segment = file2->messages[i].msg.c_str();
        sMessageTableCredits[i].msgSize = file2->messages[i].msg.size();
    }
}