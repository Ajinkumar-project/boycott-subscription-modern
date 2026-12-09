// Boycott Sub Website Logic Engine

// Register GSAP ScrollTrigger
gsap.registerPlugin(ScrollTrigger);

// Global Variables
const totalFrames = 16;
const preloadedImages = [];
let loadedCount = 0;

// Setup Elements
const canvas = document.getElementById("frame-canvas");
const ctx = canvas.getContext("2d");
const loader = document.getElementById("canvas-loader");

// Mobile menu toggle
const menuToggle = document.getElementById("menu-toggle");
const mobileNav = document.getElementById("mobile-nav-drawer");

menuToggle.addEventListener("click", () => {
    menuToggle.classList.toggle("open");
    mobileNav.classList.toggle("open");
});

// Close mobile nav when link is clicked
document.querySelectorAll(".mobile-link").forEach(link => {
    link.addEventListener("click", () => {
        menuToggle.classList.remove("open");
        mobileNav.classList.remove("open");
    });
});

// Navigation Header scroll effect
window.addEventListener("scroll", () => {
    const header = document.getElementById("main-header");
    if (window.scrollY > 50) {
        header.classList.add("scrolled");
    } else {
        header.classList.remove("scrolled");
    }
});

// 1. Dynamic Preloading of WebP Frames
function preloadFrames() {
    return new Promise((resolve) => {
        for (let i = 1; i <= totalFrames; i++) {
            const img = new Image();
            // Naming convention: frame_001.webp, frame_002.webp, etc.
            const frameNum = String(i).padStart(3, '0');
            img.src = `assets/frames/frame_${frameNum}.webp`;
            
            img.onload = () => {
                loadedCount++;
                // Update loading text if needed
                if (loadedCount === totalFrames) {
                    // Hide loader
                    gsap.to(loader, { opacity: 0, duration: 0.5, onComplete: () => {
                        loader.style.display = "none";
                    }});
                    resolve();
                }
            };
            img.onerror = () => {
                // Handle image error silently and increment loaded count to not block
                loadedCount++;
                if (loadedCount === totalFrames) {
                    gsap.to(loader, { opacity: 0, duration: 0.5, onComplete: () => {
                        loader.style.display = "none";
                    }});
                    resolve();
                }
            };
            preloadedImages.push(img);
        }
    });
}

// Draw specific frame to Canvas with crossfade/interpolation
function drawFrame(index) {
    if (index < 0 || index >= totalFrames) return;
    
    const baseIndex = Math.floor(index);
    const nextIndex = Math.min(Math.ceil(index), totalFrames - 1);
    const alpha = index - baseIndex;
    
    const imgBase = preloadedImages[baseIndex];
    const imgNext = preloadedImages[nextIndex];
    
    ctx.clearRect(0, 0, canvas.width, canvas.height);
    
    if (imgBase && imgBase.complete) {
        ctx.globalAlpha = 1.0;
        ctx.drawImage(imgBase, 0, 0, canvas.width, canvas.height);
    }
    
    if (baseIndex !== nextIndex && alpha > 0 && imgNext && imgNext.complete) {
        ctx.globalAlpha = alpha;
        ctx.drawImage(imgNext, 0, 0, canvas.width, canvas.height);
        ctx.globalAlpha = 1.0;
    }
}

// 2. Interactive 3D Rotation on Mouse Move for Hero Phone
const heroSection = document.getElementById("hero");
const heroPhone = document.getElementById("hero-phone");

if (heroSection && heroPhone) {
    heroSection.addEventListener("mousemove", (e) => {
        const { width, height } = heroSection.getBoundingClientRect();
        const mouseX = e.clientX - (heroSection.offsetLeft + width / 2);
        const mouseY = e.clientY - (heroSection.offsetTop + height / 2);
        
        // Calculate rotation degrees based on mouse position
        const rotX = (mouseY / height) * -25; // max 25deg rotation
        const rotY = (mouseX / width) * 25;
        
        gsap.to(heroPhone, {
            rotationX: rotX + 15, // base offset 15
            rotationY: rotY - 20, // base offset -20
            duration: 0.8,
            ease: "power2.out"
        });
    });
    
    // Reset rotation on mouse leave
    heroSection.addEventListener("mouseleave", () => {
        gsap.to(heroPhone, {
            rotationX: 15,
            rotationY: -20,
            rotationZ: 0,
            duration: 1.2,
            ease: "power2.out"
        });
    });
}

// 3. Initialize GSAP Scroll animations after frames are preloaded
async function initScrollAnimations() {
    await preloadFrames();
    
    // Draw initial frame
    drawFrame(0);
    
    // Create an object to tween the frame index
    const frameObj = { index: 0 };
    
    // Configure GSAP Timeline with ScrollTrigger pinning
    const tl = gsap.timeline({
        scrollTrigger: {
            trigger: "#showcase-pin",
            start: "top top",
            end: "+=350%", // Long scroll area for smooth frame transition
            scrub: 1.2,    // Smooth scrub delay
            pin: true,     // Pin the section
            anticipatePin: 1,
            invalidateOnRefresh: true
        }
    });
    
    // 3A. Animating Frame Scrubbing
    tl.to(frameObj, {
        index: totalFrames - 1,
        ease: "none",
        onUpdate: () => {
            drawFrame(frameObj.index);
        }
    }, 0);
    
    // 3B. Animating Phone 3D Transforms during scroll
    const scrollPhone = document.getElementById("scroll-phone");
    
    // Phase 1: Rotate phone to face user straight on and scale it up slightly
    tl.to(scrollPhone, {
        rotationX: 0,
        rotationY: 0,
        rotationZ: 0,
        scale: 1.05,
        duration: 0.25,
        ease: "power1.out"
    }, 0);
    
    // Phase 2: Give it dynamic rotational pivots as slides transition
    tl.to(scrollPhone, {
        rotationY: 12, // tilt right to show 3D side edge
        duration: 0.25,
        ease: "power1.inOut"
    }, 0.25);
    
    tl.to(scrollPhone, {
        rotationY: -12, // tilt left
        duration: 0.25,
        ease: "power1.inOut"
    }, 0.5);
    
    tl.to(scrollPhone, {
        rotationX: 10,
        rotationY: 10,
        duration: 0.25,
        ease: "power1.inOut"
    }, 0.75);
    
    // Return back to center
    tl.to(scrollPhone, {
        rotationX: 5,
        rotationY: -5,
        scale: 1,
        duration: 0.25,
        ease: "power1.out"
    }, 1);

    // 3C. Text Slides crossfade transitions bound to scroll percentages
    const slides = document.querySelectorAll(".showcase-slide");
    
    // Function to active a specific slide card
    function activateSlide(index) {
        slides.forEach((slide, i) => {
            if (i === index) {
                slide.classList.add("active");
                gsap.fromTo(slide, { opacity: 0, y: 30 }, { opacity: 1, y: 0, duration: 0.4 });
            } else if (slide.classList.contains("active")) {
                slide.classList.remove("active");
                gsap.to(slide, { opacity: 0, y: -30, duration: 0.3 });
            }
        });
    }

    // Scroll trigger triggers for slides based on progress of the timeline
    // 5 slides total -> dividing scrub ranges [0-0.2, 0.2-0.4, 0.4-0.6, 0.6-0.8, 0.8-1.0]
    ScrollTrigger.create({
        trigger: "#showcase-pin",
        start: "top top",
        end: "+=350%",
        onUpdate: (self) => {
            const progress = self.progress;
            let slideIndex = 0;
            
            if (progress < 0.2) {
                slideIndex = 0;
            } else if (progress >= 0.2 && progress < 0.4) {
                slideIndex = 1;
            } else if (progress >= 0.4 && progress < 0.6) {
                slideIndex = 2;
            } else if (progress >= 0.6 && progress < 0.8) {
                slideIndex = 3;
            } else {
                slideIndex = 4;
            }
            
            // Only update when index actually shifts
            const activeSlide = document.querySelector(".showcase-slide.active");
            const activeIndex = activeSlide ? parseInt(activeSlide.getAttribute("data-slide")) : 0;
            if (slideIndex !== activeIndex) {
                activateSlide(slideIndex);
            }
        }
    });
}

// 4. Screenshots Carousel Slider
const screenshotSlider = document.getElementById("screenshot-slider");
const prevBtn = document.getElementById("gallery-prev");
const nextBtn = document.getElementById("gallery-next");
const dotsContainer = document.getElementById("gallery-dots");

if (screenshotSlider) {
    const items = document.querySelectorAll(".gallery-item");
    const totalItems = items.length;
    let currentIndex = 0;
    
    // Create dots
    for (let i = 0; i < totalItems; i++) {
        const dot = document.createElement("div");
        dot.classList.add("dot");
        if (i === 0) dot.classList.add("active");
        dot.addEventListener("click", () => goToSlide(i));
        dotsContainer.appendChild(dot);
    }
    
    const dots = document.querySelectorAll(".dot");
    
    function updateSlider() {
        const itemWidth = items[0].getBoundingClientRect().width;
        // Move slider to align current item in center
        const gap = 32; // match CSS gap (2rem)
        const offset = -currentIndex * (itemWidth + gap);
        
        // On larger screens, center the active slide
        screenshotSlider.style.transform = `translateX(${offset}px)`;
        
        // Update active class
        items.forEach((item, idx) => {
            if (idx === currentIndex) {
                item.classList.add("active");
            } else {
                item.classList.remove("active");
            }
        });
        
        // Update dots
        dots.forEach((dot, idx) => {
            if (idx === currentIndex) {
                dot.classList.add("active");
            } else {
                dot.classList.remove("active");
            }
        });
    }
    
    function goToSlide(index) {
        if (index < 0) {
            currentIndex = totalItems - 1;
        } else if (index >= totalItems) {
            currentIndex = 0;
        } else {
            currentIndex = index;
        }
        updateSlider();
    }
    
    prevBtn.addEventListener("click", () => goToSlide(currentIndex - 1));
    nextBtn.addEventListener("click", () => goToSlide(currentIndex + 1));
    
    // Initial centering calculation on load
    window.addEventListener("resize", updateSlider);
    setTimeout(updateSlider, 200);
}

// 5. Interactive Mockup Screen Control (with Audio Synth feedback)
const btnMockPlay = document.getElementById("btn-mock-play");
const btnMockTheme = document.getElementById("btn-mock-theme");
const btnMockLyrics = document.getElementById("btn-mock-lyrics");

const screenPlayBtn = document.getElementById("mock-screen-play-btn");
const screenApp = document.querySelector(".mock-player-app");
const mockViewPlayer = document.getElementById("mock-view-player");
const mockViewLyrics = document.getElementById("mock-view-lyrics");
const closeLyricsBtn = document.getElementById("close-lyrics");

const statusText = document.getElementById("mock-status-text");
const equalizer = document.getElementById("mock-equalizer");
const progressBar = document.getElementById("mock-progress-bar");
const timeCurrent = document.getElementById("time-current");
const lyricsScroller = document.getElementById("lyrics-scroller");

let audioCtx = null;
let oscillator = null;
let gainNode = null;
let isPlaying = false;
let playInterval = null;
let currentProgress = 0; // seconds
const totalDuration = 150; // 2m 30s

// Audio synthesizer via Web Audio API
function initAudioSynth() {
    if (!audioCtx) {
        audioCtx = new (window.AudioContext || window.webkitAudioContext)();
    }
}

function startSynthesizer() {
    initAudioSynth();
    if (audioCtx.state === 'suspended') {
        audioCtx.resume();
    }
    
    oscillator = audioCtx.createOscillator();
    gainNode = audioCtx.createGain();
    
    oscillator.type = 'triangle'; // Smooth mellow sound
    oscillator.frequency.setValueAtTime(261.63, audioCtx.currentTime); // C4 note
    
    // Lower volume so it's pleasant and non-disruptive
    gainNode.gain.setValueAtTime(0.08, audioCtx.currentTime);
    
    oscillator.connect(gainNode);
    gainNode.connect(audioCtx.destination);
    
    oscillator.start();
    
    // Play a basic continuous melodic sequence by changing frequencies
    let beat = 0;
    const notes = [261.63, 293.66, 329.63, 349.23, 392.00, 349.23, 329.63, 293.66];
    
    playInterval = setInterval(() => {
        if (!isPlaying) return;
        
        // Progress Time tick
        currentProgress++;
        if (currentProgress >= totalDuration) {
            currentProgress = 0;
        }
        
        // Update labels
        const mins = Math.floor(currentProgress / 60);
        const secs = String(currentProgress % 60).padStart(2, '0');
        timeCurrent.innerText = `${mins}:${secs}`;
        progressBar.style.width = `${(currentProgress / totalDuration) * 100}%`;
        
        // Change note on oscillator for simple synth flow
        const noteFreq = notes[beat % notes.length];
        if (oscillator) {
            oscillator.frequency.setValueAtTime(noteFreq, audioCtx.currentTime);
        }
        
        // Handle lyric active line highlights if lyrics panel is active
        updateActiveLyric(currentProgress);
        
        beat++;
    }, 1000);
}

function stopSynthesizer() {
    if (oscillator) {
        oscillator.stop();
        oscillator.disconnect();
        oscillator = null;
    }
    if (playInterval) {
        clearInterval(playInterval);
        playInterval = null;
    }
}

// Highlight lyric line matching current timestamp
function updateActiveLyric(time) {
    const lyricLines = document.querySelectorAll(".lyric-line");
    let activeLine = null;
    
    lyricLines.forEach((line) => {
        const lineTime = parseInt(line.getAttribute("data-time"));
        // We highlight lines matching the time intervals (simplistic loop)
        if (time >= lineTime) {
            activeLine = line;
        }
    });
    
    if (activeLine) {
        lyricLines.forEach(line => line.classList.remove("highlight"));
        activeLine.classList.add("highlight");
        
        // Scroll scroller container so active lyric is centered
        const containerHeight = lyricsScroller.clientHeight;
        const lineOffsetTop = activeLine.offsetTop;
        const lineOriginalHeight = activeLine.clientHeight;
        
        gsap.to(lyricsScroller, {
            scrollTop: lineOffsetTop - containerHeight / 2 + lineOriginalHeight / 2,
            duration: 0.4
        });
    }
}

function togglePlayState() {
    isPlaying = !isPlaying;
    
    if (isPlaying) {
        // Start playing
        btnMockPlay.classList.add("active");
        btnMockPlay.querySelector(".btn-play-text").innerText = "Stop Simulated Audio";
        screenPlayBtn.innerText = "❚❚";
        statusText.innerText = "Playing Audio Sync";
        statusText.className = "status-online";
        equalizer.classList.add("playing");
        
        startSynthesizer();
    } else {
        // Stop playing
        btnMockPlay.classList.remove("active");
        btnMockPlay.querySelector(".btn-play-text").innerText = "Simulate Streaming Audio";
        screenPlayBtn.innerText = "▶";
        statusText.innerText = "Idle";
        statusText.className = "status-offline";
        equalizer.classList.remove("playing");
        
        stopSynthesizer();
    }
}

btnMockPlay.addEventListener("click", togglePlayState);
screenPlayBtn.addEventListener("click", togglePlayState);

// Toggle mock app theme
btnMockTheme.addEventListener("click", () => {
    screenApp.classList.toggle("dark-theme");
    screenApp.classList.toggle("light-theme");
    
    // Rotate interactive phone on Z slightly for animation flair
    const currentRotZ = screenApp.classList.contains("light-theme") ? 5 : 0;
    gsap.to("#demo-phone", {
        rotationZ: currentRotZ,
        duration: 0.6,
        ease: "power2.out"
    });
});

// Lyrics panel navigation
btnMockLyrics.addEventListener("click", () => {
    mockViewPlayer.classList.remove("active");
    mockViewLyrics.classList.add("active");
});

closeLyricsBtn.addEventListener("click", () => {
    mockViewLyrics.classList.remove("active");
    mockViewPlayer.classList.add("active");
});

// Run Initializations
window.addEventListener("DOMContentLoaded", () => {
    initScrollAnimations();
});
