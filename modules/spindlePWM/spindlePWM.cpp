#include "spindlePWM.h"

#include <cstring>

#include "hardware/clocks.h"
#include "hardware/gpio.h"
#include "hardware/pwm.h"

namespace {
bool parseGpPin(const std::string& portAndPin, unsigned int& pin)
{
    if (portAndPin.size() != 4 || portAndPin[0] != 'G' || portAndPin[1] != 'P')
    {
        return false;
    }

    if (portAndPin[2] < '0' || portAndPin[2] > '9' || portAndPin[3] < '0' || portAndPin[3] > '9')
    {
        return false;
    }

    pin = static_cast<unsigned int>(portAndPin[2] - '0') * 10U + static_cast<unsigned int>(portAndPin[3] - '0');
    return pin <= 29U;
}
}

/***********************************************************************
                MODULE CONFIGURATION AND CREATION FROM JSON
************************************************************************/

void createSpindlePWM()
{
    const char* comment = module["Comment"];
    printf("\n%s\n", comment == nullptr ? "Spindle PWM" : comment);

    int sp = module["SP[i]"];
    if (sp < 0 || sp >= VARIABLES)
    {
        printf("Error - Spindle PWM SP[i] out of range: %d\n", sp);
        return;
    }

    const char* pin = module["Pin"];
    if (pin == nullptr)
    {
        printf("Warning - Spindle PWM ignored, missing JSON field 'Pin' for RP2040 target\n");
        return;
    }

    unsigned int parsedPin;
    if (!parseGpPin(pin, parsedPin))
    {
        printf("Warning - Spindle PWM ignored, invalid Pin '%s'\n", pin);
        return;
    }

    uint32_t frequency = module["PWM Frequency"];
    if (frequency == 0)
    {
        frequency = 1000;
    }

    const char* invert = module["Invert"];
    bool inv = (invert != nullptr && !strcmp(invert, "True"));

    Module* spindle = new SpindlePWM(sp, pin, frequency, inv);
    servoThread->registerModule(spindle);
}

/***********************************************************************
                METHOD DEFINITIONS
************************************************************************/

SpindlePWM::SpindlePWM(int setPointIndex, std::string pin, uint32_t pwmFrequencyHz, bool invertOutput) :
    setPointIndex(setPointIndex),
    pwmPulseWidth(-1.0f),
    pwmFrequencyHz(pwmFrequencyHz),
    invertOutput(invertOutput),
    wrapValue(999)
{
    if (!parseGpPin(pin, this->gpioPin))
    {
        printf("Error - Spindle PWM invalid pin '%s'\n", pin.c_str());
        this->gpioPin = 0U;
        return;
    }

    gpio_set_function(this->gpioPin, GPIO_FUNC_PWM);

    this->sliceNumber = pwm_gpio_to_slice_num(this->gpioPin);
    this->channelNumber = pwm_gpio_to_channel(this->gpioPin);

    float clockHz = static_cast<float>(clock_get_hz(clk_sys));
    float div = clockHz / (static_cast<float>(this->pwmFrequencyHz) * static_cast<float>(this->wrapValue + 1U));

    if (div < 1.0f)
    {
        div = 1.0f;
    }
    else if (div > 255.0f)
    {
        div = 255.0f;
    }

    pwm_set_clkdiv(this->sliceNumber, div);
    pwm_set_wrap(this->sliceNumber, this->wrapValue);
    pwm_set_chan_level(this->sliceNumber, this->channelNumber, this->invertOutput ? (this->wrapValue + 1U) : 0);
    pwm_set_enabled(this->sliceNumber, true);
}

void SpindlePWM::update()
{
    rxData_t* currentRxPacket = getCurrentRxBuffer(&rxPingPongBuffer);
    float duty = currentRxPacket->setPoint[this->setPointIndex];

    if (duty > 100.0f)
    {
        duty = 100.0f;
    }
    else if (duty < 0.0f)
    {
        duty = 0.0f;
    }

    if (duty != this->pwmPulseWidth)
    {
        this->pwmPulseWidth = duty;

        uint16_t maxLevel = this->wrapValue + 1U;
        uint16_t level = static_cast<uint16_t>((this->pwmPulseWidth / 100.0f) * static_cast<float>(maxLevel));
        if (level > maxLevel)
        {
            level = maxLevel;
        }

        if (this->invertOutput)
        {
            level = maxLevel - level;
        }

        pwm_set_chan_level(this->sliceNumber, this->channelNumber, level);
    }

    txData_t* currentTxPacket = getCurrentTxBuffer(&txPingPongBuffer);
    currentTxPacket->processVariable[this->setPointIndex] = this->pwmPulseWidth;
}

void SpindlePWM::slowUpdate()
{
    return;
}
