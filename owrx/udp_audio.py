import numpy as np
import socket
import logging

from csdr.module import ThreadModule
from csdr.chain.demodulator import BaseDemodulatorChain
from pycsdr.modules import FmDemod, Agc, Lowpass
from pycsdr.types import Format, AgcProfile

logger = logging.getLogger("owrx.udp")

UDP_OUT_GAIN = 0.5
UDP_HOST = "127.0.0.1"
UDP_SEND_PORT = 25025
UDP_RECV_PORT = 25026


class UdpAudioReplace(ThreadModule):
    """
    Threaded streaming module:
      - input:  Format.FLOAT (float32 PCM, bytes via memoryview)
      - output: Format.FLOAT (float32 PCM, bytes)
    Behavior in UDP mode (REQUIRED):
      - always send demod audio to UDP 25025
      - always replace output with bytes received from UDP 25026
      - if insufficient UDP-in data, output silence for the missing portion
      - packet-size agnostic: buffers UDP-in and slices to match chain block sizes
    """

    def __init__(self, host=UDP_HOST, send_port=UDP_SEND_PORT, recv_port=UDP_RECV_PORT):
        self.host = host
        self.send_port = send_port
        self.recv_port = recv_port

        # UDP send socket
        self.tx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)

        # UDP receive socket
        self.rx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.rx.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.rx.bind((self.host, self.recv_port))
        self.rx.setblocking(False)

        # Buffer for received bytes (from UDP 25026)
        self._rx_buf = bytearray()

        super().__init__()

        logger.info("UdpAudioReplace initialized: send %s:%d, recv %s:%d",
                    self.host, self.send_port, self.host, self.recv_port)

    def getInputFormat(self) -> Format:
        return Format.FLOAT

    def getOutputFormat(self) -> Format:
        return Format.FLOAT

    def stop(self):
        # Stop the thread loop and unblock reader
        super().stop()
        try:
            self.tx.close()
        except Exception:
            pass
        try:
            self.rx.close()
        except Exception:
            pass
        logger.info("UdpAudioReplace stopped")

    def _rx_drain(self):
        # Drain all pending UDP packets into _rx_buf
        while True:
            try:
                data, _ = self.rx.recvfrom(65536)
                if not data:
                    break
                self._rx_buf.extend(data)
            except BlockingIOError:
                break

    def _rx_take_exact(self, nbytes: int) -> bytes:
        """
        Return exactly nbytes:
          - if rx buffer has enough, slice it out
          - if not enough, pad with zeros (silence)
        """
        if nbytes <= 0:
            return b""

        if len(self._rx_buf) >= nbytes:
            out = bytes(self._rx_buf[:nbytes])
            del self._rx_buf[:nbytes]
            return out

        # Not enough: output what we have + pad zeros
        out = bytes(self._rx_buf)
        self._rx_buf.clear()
        return out + (b"\x00" * (nbytes - len(out)))

    def run(self):
        logger.info("UdpAudioReplace thread started")
        while self.doRun:
            mv = self.reader.read()   # blocks until data or stop()
            if mv is None:
                break
            
            # mv is a memoryview of float32 bytes
            in_bytes = mv.tobytes()
            
            # Apply discriminator gain for UDP-out (float32 little-endian)
            if UDP_OUT_GAIN != 1.0:
                f = np.frombuffer(in_bytes, dtype=np.float32)
                f = (f * UDP_OUT_GAIN).astype(np.float32, copy=False)
                in_bytes = f.tobytes()
            
            # REQUIRED: always send demod audio out
            try:
                self.tx.sendto(in_bytes, (self.host, self.send_port))
            except Exception as e:
                logger.exception("UDP send failed: %s", e)
            # REQUIRED: always replace with UDP-in audio
            self._rx_drain()
            out_bytes = self._rx_take_exact(len(in_bytes))

            # Write bytes downstream
            try:
                self.writer.write(out_bytes)
            except Exception as e:
                logger.exception("writer.write failed: %s", e)
                break

        logger.info("UdpAudioReplace thread exiting")


class UdpNFm(BaseDemodulatorChain):
    """
    UDP mode demod chain:
      IQ (complex float) -> FmDemod -> UdpAudioReplace -> Agc -> output float
    NOTE: No Limit, no NfmDeemphasis (required replacement behavior).
    """
    def __init__(self, sampleRate: int, agcProfile: AgcProfile = AgcProfile.SLOW):
        self.sampleRate = sampleRate

        agc = Agc(Format.FLOAT)
        agc.setProfile(agcProfile)
        agc.setMaxGain(3)

        workers = [
            FmDemod(),
            Lowpass(Format.FLOAT, 6000.0),
            UdpAudioReplace(),
            agc,
        ]
        super().__init__(workers)

    def setSampleRate(self, sampleRate: int) -> None:
        # Keep for consistency with OpenWebRX calling demodulator.setSampleRate(...)
        self.sampleRate = sampleRate
