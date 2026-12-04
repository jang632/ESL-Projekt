import socket
import struct
import collections
import math
import matplotlib.pyplot as plt
import matplotlib.animation as animation

# --- KONFIGURACJA ---
UDP_IP = "0.0.0.0"
UDP_PORT = 5001
PACKET_SIZE = 1440
MAX_POINTS = 4000 
FS = 50000.0 # Częstotliwość próbkowania w Hz

sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.bind((UDP_IP, UDP_PORT))
sock.setblocking(False)

# Inicjalizacja list zerami
x_data = list(range(MAX_POINTS))
data_v_grid = collections.deque([0.0] * MAX_POINTS, maxlen=MAX_POINTS)
data_phase  = collections.deque([0.0] * MAX_POINTS, maxlen=MAX_POINTS)
data_omega  = collections.deque([50.0] * MAX_POINTS, maxlen=MAX_POINTS)
data_error  = collections.deque([0.0] * MAX_POINTS, maxlen=MAX_POINTS) # Nowa lista na błąd

# Dodajemy 4 okna zamiast 3, zwiększamy lekko wysokość figury
fig, (ax1, ax2, ax3, ax4) = plt.subplots(4, 1, figsize=(12, 10))
fig.canvas.manager.set_window_title('SOGI-PLL: Real-Time Dashboard')

# Inicjalizacja linii wykresów
line_v, = ax1.plot(x_data, list(data_v_grid), color='#1f77b4', linewidth=1.2)
line_p, = ax2.plot(x_data, list(data_phase),  color='#d62728', linewidth=1.2)
line_o, = ax3.plot(x_data, list(data_omega),  color='#2ca02c', linewidth=1.2)
line_e, = ax4.plot(x_data, list(data_error),  color='#9467bd', linewidth=1.2) # Fioletowy wykres błędu

ax1.set_ylabel('V_Grid [V]')
ax2.set_ylabel('Phase [rad]')
ax3.set_ylabel('Omega [Hz]')
ax4.set_ylabel('Phase Err [°]')

# --- USTAWIENIE SZTYWNYCH LIMITÓW OSI Y ---
ax1.set_ylim(-12, 12)
ax2.set_ylim(0, 7)
ax3.set_ylim(45, 55)
ax4.set_ylim(-5, 5) # Skala dla błędu fazy od -5° do +5° (możesz dopasować)

for ax in (ax1, ax2, ax3, ax4):
    ax.grid(True, linestyle='--', alpha=0.7)
    ax.set_xlim(0, MAX_POINTS)
    ax.set_xticklabels([])

plt.tight_layout(rect=[0, 0, 1, 0.95]) # Zostawiamy miejsce na górze na duży tekst

# --- ZMIENNE GLOBALNE ---
last_omega_hz = 50.0
current_error_deg = 0.0
EMA_ALPHA = 0.05 

def update_plot(frame):
    global last_omega_hz, current_error_deg
    packets_received = 0
    new_data = False
    
    try:
        while packets_received < 50:
            packet, addr = sock.recvfrom(2048)
            
            if len(packet) == PACKET_SIZE:
                packets_received += 1
                new_data = True
                
                for raw_vgrid, raw_phase, raw_omega in struct.iter_unpack('<iii4x', packet):
                    
                    # 1. Napięcie
                    vgrid_adc = (raw_vgrid / 32768.0) * 5.12
                    vgrid_actual = (vgrid_adc * 10.1) - 0.045
                    
                    # 2. Faza
                    phase_real = raw_phase / 268435456.0 
                    
                    # 3. Omega (z zastosowaniem filtru wizualnego)
                    omega_rad_s = raw_omega / 2097152.0
                    raw_omega_hz = omega_rad_s / (2.0 * math.pi)
                    
                    last_omega_hz = (EMA_ALPHA * raw_omega_hz) + ((1.0 - EMA_ALPHA) * last_omega_hz)
                    
                    # Dodawanie danych do tablic
                    data_v_grid.append(vgrid_actual)
                    data_phase.append(phase_real)
                    data_omega.append(last_omega_hz)
                    data_error.append(current_error_deg) # Wypełniamy bufor błędu
                    
    except BlockingIOError:
        pass 
        
    if new_data:
        # Aktualizacja wykresów
        line_v.set_ydata(list(data_v_grid))
        line_p.set_ydata(list(data_phase))
        line_o.set_ydata(list(data_omega))
        line_e.set_ydata(list(data_error))
        
        # --- WYLICZANIE BŁĘDU FAZY "W TLE" ---
        v_list = list(data_v_grid)[-1000:]
        p_list = list(data_phase)[-1000:]
        
        idx_phase_zero = -1
        idx_vgrid_zero = -1
        
        for i in range(len(p_list)-1, 0, -1):
            if p_list[i] < 1.0 and p_list[i-1] > 5.0:
                idx_phase_zero = i
                break
                
        for i in range(len(v_list)-1, 0, -1):
            if v_list[i] >= 0.0 and v_list[i-1] < 0.0:
                idx_vgrid_zero = i
                break
        
        if idx_phase_zero != -1 and idx_vgrid_zero != -1:
            delta_samples = idx_phase_zero - idx_vgrid_zero 
            current_error_deg = delta_samples * (1.0 / FS) * last_omega_hz * 360.0
            
        # --- DYNAMICZNY WYŚWIETLACZ NUMERYCZNY (NA GÓRZE OKNA) ---
        title_text = f"SOGI-PLL  |  Omega: {last_omega_hz:.3f} Hz  |  Błąd fazy: {current_error_deg:+.2f}°"
        fig.suptitle(title_text, fontsize=16, fontweight='bold', color='#333333')

    return line_v, line_p, line_o, line_e

ani = animation.FuncAnimation(fig, update_plot, interval=20, blit=False, cache_frame_data=False)

print(f"Czekam na dane (UDP port {UDP_PORT})...")
plt.show()