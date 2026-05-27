#ifndef SPINDLEPWM_H
#define SPINDLEPWM_H

#include <cstdint>
#include <string>

#include "../extern.h"
#include "../module.h"

void createSpindlePWM(void);

class SpindlePWM : public Module
{
    private:

        int setPointIndex;
        float pwmPulseWidth;

        uint32_t pwmFrequencyHz;
        bool invertOutput;
        uint16_t wrapValue;

        unsigned int gpioPin;
        unsigned int sliceNumber;
        unsigned int channelNumber;

    public:

        SpindlePWM(int, std::string, uint32_t, bool);

        virtual void update(void);
        virtual void slowUpdate(void);
};

#endif
