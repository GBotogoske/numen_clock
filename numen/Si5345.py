
from pyftdi.i2c import I2cController

class Si5345:
    REG_PAGE_SELECT = 0x0001
    REG_RESET = 0x001C

    def __init__(self, i2c_addr, url="ftdi://ftdi:2232:4:7/2", frequency=100000.0):
        self.i2c_addr = i2c_addr
        self.ctrl = I2cController()
        self.ctrl.configure(url, frequency=frequency)
        self.port = self.ctrl.get_port(i2c_addr)

    def set_page(self, address):
        page = (address >> 8) & 0xFF
        self.port.write_to(self.REG_PAGE_SELECT & 0xFF, bytes([page]))

    def read_register(self, reg_addr):
        self.set_page(reg_addr)
        return self.port.read_from(reg_addr & 0xFF, 1)[0]

    def write_register(self, reg_addr, value):
        self.set_page(reg_addr)
        self.port.write_to(reg_addr & 0xFF, bytes([value & 0xFF]))

    def reset(self):
        self.write_register(self.REG_RESET, 1)
